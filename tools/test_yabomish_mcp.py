#!/usr/bin/env python3
"""Tests for the standalone Yabomish local MCP helper (issue #107).

Self-contained: stdlib only, no real Docker daemon, no real macOS selection
capture (the deterministic context JSON override is used), no network beyond
127.0.0.1 test servers.
"""

from __future__ import annotations

import concurrent.futures
import errno
import http.client
import json
import os
import re
import select
import signal
import shutil
import stat
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import urllib.request
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

TOOLS_DIR = Path(__file__).resolve().parent
ROOT = TOOLS_DIR.parent
SCRIPT = TOOLS_DIR / "yabomish_mcp.py"
sys.path.insert(0, str(TOOLS_DIR))

import yabomish_mcp as mcp  # noqa: E402


_MISSING = object()


def _free_port_server(app):
    server = mcp.YabomishHTTPServer(app, 0)
    thread = threading.Thread(
        target=server.serve_forever,
        kwargs={"poll_interval": 0.05},
        daemon=True,
    )
    thread.start()
    return server, thread


def _write_json(path: Path, payload) -> None:
    path.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")


class ServerTestCase(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="yabomish-mcp-test-"))
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        self.vault = self.tmp / "vault"
        self.vault.mkdir()
        self.context_file = self.tmp / "context.json"
        self.write_context()
        self._saved_context_env = os.environ.pop("YABOMISH_MCP_CONTEXT_FILE", None)
        self.addCleanup(self._restore_context_env)
        self._servers = []

    def _restore_context_env(self):
        if self._saved_context_env is None:
            os.environ.pop("YABOMISH_MCP_CONTEXT_FILE", None)
        else:
            os.environ["YABOMISH_MCP_CONTEXT_FILE"] = self._saved_context_env

    def write_context(self, **fields):
        data = {
            "app": "Notes",
            "bundleId": "com.example.notes",
            "windowTitle": "Example Window",
            "selection": "Selected text",
            "recentInput": "",
            "secure": False,
        }
        data.update(fields)
        _write_json(self.context_file, data)

    def write_context_at(self, path: Path, **fields):
        data = {
            "app": "Notes",
            "bundleId": "com.example.notes",
            "windowTitle": "Example Window",
            "selection": "Selected text",
            "recentInput": "",
            "secure": False,
        }
        data.update(fields)
        _write_json(path, data)

    def start_server(
        self,
        *,
        vault=_MISSING,
        token=None,
        audit_log=None,
        context_file=_MISSING,
        live_capture=False,
        runner=None,
        docker_binary="docker",
    ):
        vault_arg = str(self.vault) if vault is _MISSING else (str(vault) if vault is not None else None)
        if audit_log is True:
            audit_log = str(self.tmp / "audit.jsonl")
        elif audit_log is not None:
            audit_log = str(audit_log)
        ctx = str(self.context_file) if context_file is _MISSING else (
            str(context_file) if context_file is not None else None
        )
        app = mcp.App(
            vault=vault_arg,
            token=token,
            audit_log=audit_log,
            context_file=ctx,
            live_capture=live_capture,
            runner=runner,
            docker_binary=docker_binary,
        )
        server, thread = _free_port_server(app)
        self._servers.append((server, thread))
        self.addCleanup(self._stop_server, server, thread)
        return SimpleNamespace(app=app, server=server, thread=thread, port=server.server_address[1])

    @staticmethod
    def _stop_server(server, thread):
        server.shutdown()
        server.server_close()
        thread.join(timeout=3)

    def request(self, server, method, path, body=None, headers=None):
        headers = dict(headers or {})
        if (
            method == "POST"
            and body is not None
            and not isinstance(body, (bytes, bytearray))
        ):
            body = json.dumps(body, ensure_ascii=False).encode("utf-8")
            headers.setdefault("Content-Type", "application/json")
        conn = http.client.HTTPConnection("127.0.0.1", server.port, timeout=5)
        try:
            conn.request(method, path, body=body, headers=headers)
            response = conn.getresponse()
            raw = response.read()
            return response.status, dict(response.getheaders()), raw
        finally:
            conn.close()

    def rpc_raw(self, server, payload, token=None, headers=None):
        hdrs = dict(headers or {})
        if token is not None:
            hdrs["Authorization"] = f"Bearer {token}"
        return self.request(server, "POST", "/mcp", body=payload, headers=hdrs)

    def rpc(self, server, method, params=_MISSING, request_id=1, token=None, headers=None):
        payload = {"jsonrpc": "2.0", "id": request_id, "method": method}
        if params is not _MISSING:
            payload["params"] = params
        status, response_headers, raw = self.rpc_raw(server, payload, token=token, headers=headers)
        self.assertEqual(status, 200, raw)
        self.assertEqual(response_headers.get("Content-Type"), "application/json")
        return json.loads(raw.decode("utf-8"))

    def notify(self, server, method, token=None):
        payload = {"jsonrpc": "2.0", "method": method}
        return self.rpc_raw(server, payload, token=token)

    def tool_result(self, server, name, arguments, token=None):
        response = self.rpc(
            server,
            "tools/call",
            {"name": name, "arguments": arguments},
            token=token,
        )
        self.assertIn("result", response, response)
        result = response["result"]
        self.assertIn("content", result)
        self.assertIn("structuredContent", result)
        self.assertIn("isError", result)
        self.assertEqual(result["content"][0]["type"], "text")
        self.assertEqual(json.loads(result["content"][0]["text"]), result["structuredContent"])
        return result

    def call_tool_ok(self, server, name, arguments, token=None):
        result = self.tool_result(server, name, arguments, token=token)
        self.assertFalse(result["isError"], result)
        return result["structuredContent"]

    def call_tool_error(self, server, name, arguments, expected_codes=None, token=None):
        result = self.tool_result(server, name, arguments, token=token)
        payload = result["structuredContent"]
        self.assertTrue(result["isError"], payload)
        self.assertFalse(payload.get("ok"))
        error = payload["error"]
        self.assertIsInstance(error.get("code"), str)
        self.assertIsInstance(error.get("message"), str)
        if isinstance(expected_codes, str):
            expected_codes = (expected_codes,)
        if expected_codes is not None:
            self.assertIn(error["code"], expected_codes, payload)
        return error


class ProtocolAndHTTPTests(ServerTestCase):
    def test_initialize_echoes_supported_version_and_falls_back(self):
        server = self.start_server()
        for requested, expected in (
            ("2025-06-18", "2025-06-18"),
            ("2025-03-26", "2025-03-26"),
            ("2024-11-05", "2024-11-05"),
            ("1999-01-01", mcp.LATEST_PROTOCOL_VERSION),
        ):
            response = self.rpc(
                server,
                "initialize",
                {
                    "protocolVersion": requested,
                    "capabilities": {},
                    "clientInfo": {"name": "test-client", "version": "1"},
                },
            )
            result = response["result"]
            self.assertEqual(result["protocolVersion"], expected)
            self.assertEqual(result["serverInfo"]["name"], mcp.SERVICE_NAME)
            self.assertIn("tools", result["capabilities"])
        # missing protocolVersion
        response = self.rpc(server, "initialize", {})
        self.assertEqual(
            response["result"]["protocolVersion"], mcp.LATEST_PROTOCOL_VERSION
        )

    def test_notifications_initialized_returns_202_and_ping_works(self):
        server = self.start_server()
        status, headers, raw = self.notify(server, "notifications/initialized")
        self.assertEqual(status, 202)
        self.assertEqual(raw, b"")
        self.assertEqual(headers.get("Content-Type"), "application/json")
        response = self.rpc(server, "ping")
        self.assertEqual(response["result"], {})
        # A request with an id always gets a JSON-RPC response, even for notifications/*.
        status, _, raw = self.rpc_raw(
            server, {"jsonrpc": "2.0", "id": 9, "method": "notifications/initialized"}
        )
        self.assertEqual(status, 200)
        parsed = json.loads(raw)
        self.assertEqual(parsed["id"], 9)
        self.assertEqual(parsed["error"]["code"], -32601)
        # Invalid version without id must produce Invalid Request id null, not silence.
        status, _, raw = self.rpc_raw(server, {"jsonrpc": "1.0", "method": "ping"})
        parsed = json.loads(raw)
        self.assertEqual(parsed["id"], None)
        self.assertEqual(parsed["error"]["code"], -32600)

    def test_parent_pid_watchdog_exits_when_parent_dies(self):
        parent_code = """
import os, subprocess, sys, time
child = subprocess.Popen(
    [sys.executable, sys.argv[1], "--port", "0", "--parent-pid", str(os.getpid())],
    stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
)
line = child.stdout.readline()
print(line.strip(), flush=True)
time.sleep(60)
"""
        parent = subprocess.Popen(
            [sys.executable, "-c", parent_code, str(SCRIPT)],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        try:
            ready, _, _ = select.select([parent.stdout], [], [], 5)
            self.assertTrue(ready, "parent did not report helper startup")
            info = json.loads(parent.stdout.readline())
            port = info["port"]
            # Confirm child is serving while parent is alive.
            req = urllib.request.Request(f"http://127.0.0.1:{port}/healthz")
            with urllib.request.urlopen(req, timeout=2) as resp:
                self.assertEqual(resp.status, 200)
            os.kill(parent.pid, signal.SIGKILL)
            parent.wait(timeout=3)
            deadline = time.time() + 3.0
            stopped = False
            while time.time() < deadline:
                try:
                    urllib.request.urlopen(f"http://127.0.0.1:{port}/healthz", timeout=0.3)
                    time.sleep(0.1)
                except Exception:
                    stopped = True
                    break
            self.assertTrue(stopped, "helper did not exit after parent died")
        finally:
            if parent.poll() is None:
                os.kill(parent.pid, signal.SIGKILL)
                parent.wait(timeout=3)

    def test_rejects_foreign_host_and_origin_dns_rebinding(self):
        server = self.start_server()
        status, _, raw = self.request(
            server, "GET", "/healthz", headers={"Host": "attacker.example:8765"}
        )
        self.assertEqual(status, 403)
        self.assertEqual(json.loads(raw)["error"]["code"], "forbidden_origin")
        status, _, raw = self.request(
            server, "GET", "/healthz", headers={"Origin": "http://attacker.example"}
        )
        self.assertEqual(status, 403)
        status, _, raw = self.request(
            server,
            "POST",
            "/mcp",
            body={"jsonrpc": "2.0", "id": 1, "method": "ping"},
            headers={"Origin": "http://attacker.example"},
        )
        self.assertEqual(status, 403)
        allowed_origin = f"http://127.0.0.1:{server.port}"
        status, _, raw = self.request(
            server,
            "POST",
            "/mcp",
            body={"jsonrpc": "2.0", "id": 1, "method": "ping"},
            headers={"Origin": allowed_origin},
        )
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(raw)["result"], {})

    def test_tools_list_contains_exact_whitelist(self):
        server = self.start_server()
        response = self.rpc(server, "tools/list", {})
        tools = response["result"]["tools"]
        self.assertEqual({tool["name"] for tool in tools}, set(mcp.TOOL_NAMES))
        self.assertEqual(len(tools), 5)
        self.assertEqual(
            set(mcp.TOOL_NAMES),
            {"get_selection", "get_context", "search_vault", "append_inbox", "create_chart"},
        )
        for tool in tools:
            schema = tool["inputSchema"]
            self.assertEqual(schema["type"], "object")
            self.assertIs(schema["additionalProperties"], False)
        chart = next(tool for tool in tools if tool["name"] == "create_chart")
        self.assertEqual(
            set(chart["inputSchema"]["properties"]["type"]["enum"]),
            set(mcp.CHART_TYPES),
        )

    def test_jsonrpc_and_http_errors_are_structured(self):
        server = self.start_server()
        # Parse error (HTTP 400 with JSON-RPC envelope).
        status, headers, raw = self.request(
            server,
            "POST",
            "/mcp",
            body=b"{not json",
            headers={"Content-Type": "application/json"},
        )
        self.assertEqual(status, 400)
        self.assertEqual(headers.get("Content-Type"), "application/json")
        parsed = json.loads(raw)
        self.assertEqual(parsed["jsonrpc"], "2.0")
        self.assertIsNone(parsed["id"])
        self.assertEqual(parsed["error"]["code"], -32700)
        self.assertNotIn("Traceback", raw.decode())

        # Unknown method.
        response = self.rpc(server, "does/not/exist")
        self.assertEqual(response["error"]["code"], -32601)
        self.assertEqual(response["error"]["data"]["code"], "method_not_found")

        # Missing method / wrong version.
        response = self.rpc_raw(server, {"jsonrpc": "2.0", "id": 1})[2]
        parsed = json.loads(response)
        self.assertEqual(parsed["error"]["code"], -32600)
        response = self.rpc_raw(
            server, {"jsonrpc": "1.0", "id": 1, "method": "ping"}
        )[2]
        self.assertEqual(json.loads(response)["error"]["code"], -32600)

        # Unknown tool is a JSON-RPC error with structured data.
        response = self.rpc(server, "tools/call", {"name": "delete_vault", "arguments": {}})
        self.assertEqual(response["error"]["code"], -32602)
        self.assertEqual(response["error"]["data"]["code"], "unknown_tool")

        # Invalid tools/call params.
        for params in (
            {},
            {"name": "search_vault", "arguments": []},
            {"name": 123, "arguments": {}},
        ):
            response = self.rpc(server, "tools/call", params)
            self.assertEqual(response["error"]["code"], -32602)
            self.assertEqual(response["error"]["data"]["code"], "invalid_params")

        # HTTP-level structured errors.
        status, headers, raw = self.request(
            server,
            "POST",
            "/mcp",
            body=b"{}",
            headers={"Content-Type": "text/plain"},
        )
        self.assertEqual(status, 415)
        self.assertEqual(headers.get("Content-Type"), "application/json")
        self.assertFalse(json.loads(raw)["ok"])
        self.assertEqual(json.loads(raw)["error"]["code"], "unsupported_media_type")

        status, headers, raw = self.request(server, "GET", "/mcp")
        self.assertEqual(status, 405)
        self.assertEqual(headers.get("Content-Type"), "application/json")
        self.assertFalse(json.loads(raw)["ok"])

        status, headers, raw = self.request(server, "DELETE", "/mcp")
        self.assertEqual(status, 405)
        self.assertFalse(json.loads(raw)["ok"])

        status, headers, raw = self.request(server, "POST", "/other", body={})
        self.assertEqual(status, 404)
        self.assertEqual(json.loads(raw)["error"]["code"], "not_found")

    def test_healthz_json_and_head(self):
        server = self.start_server()
        status, headers, raw = self.request(server, "GET", "/healthz")
        self.assertEqual(status, 200)
        self.assertEqual(headers.get("Content-Type"), "application/json")
        payload = json.loads(raw)
        self.assertIs(payload["ok"], True)
        self.assertEqual(payload["service"], mcp.SERVICE_NAME)
        self.assertEqual(payload["status"], "ok")
        self.assertNotIn(str(server.app.root), raw.decode())
        status, headers, raw = self.request(server, "HEAD", "/healthz")
        self.assertEqual(status, 200)
        self.assertEqual(headers.get("Content-Type"), "application/json")
        self.assertEqual(raw, b"")

    def test_binds_only_loopback_and_rejects_host_override(self):
        server = self.start_server()
        self.assertEqual(server.server.server_address[0], "127.0.0.1")
        self.assertEqual(server.server.socket.getsockname()[0], "127.0.0.1")
        self.assertEqual(mcp.HOST, "127.0.0.1")
        parser_dests = {action.dest for action in mcp.build_parser()._actions}
        self.assertNotIn("host", parser_dests)
        result = subprocess.run(
            [
                sys.executable,
                str(SCRIPT),
                "--port",
                "0",
                "--vault",
                str(self.vault),
                "--host",
                "0.0.0.0",
            ],
            cwd=str(ROOT),
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout.strip(), "")

    def test_bearer_token_auth(self):
        token = "tunnel-secret-token-123"
        server = self.start_server(token=token)
        status, headers, raw = self.rpc_raw(
            server, {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}}
        )
        self.assertEqual(status, 401)
        self.assertEqual(headers.get("Content-Type"), "application/json")
        self.assertIn("Bearer", headers.get("WWW-Authenticate", ""))
        self.assertFalse(json.loads(raw)["ok"])
        self.assertEqual(json.loads(raw)["error"]["code"], "unauthorized")
        self.assertNotIn(token, raw.decode())
        for header in ("Bearer wrong-token", f"Basic {token}", "Bearer", token):
            status, _, raw = self.rpc_raw(
                server,
                {"jsonrpc": "2.0", "id": 1, "method": "ping"},
                headers={"Authorization": header},
            )
            self.assertEqual(status, 401, header)
            self.assertNotIn(token, raw.decode())
        status, _, _ = self.request(server, "GET", "/healthz")
        self.assertEqual(status, 200)
        response = self.rpc(server, "initialize", {}, token=token)
        self.assertEqual(response["result"]["protocolVersion"], mcp.LATEST_PROTOCOL_VERSION)
        status, _, raw = self.notify(server, "notifications/initialized", token=token)
        self.assertEqual(status, 202)
        self.assertEqual(raw, b"")
        # Token is not echoed in a successful response either.
        self.assertNotIn(token, json.dumps(response))


class ContextTests(ServerTestCase):
    def test_get_selection_and_context_from_file(self):
        self.write_context(
            app="Safari",
            bundleId="com.apple.Safari",
            windowTitle="Article Window",
            selection="Hello  世界\nsecond line",
            recentInput="recent typing",
        )
        server = self.start_server()
        selection = self.call_tool_ok(server, "get_selection", {})
        self.assertEqual(
            selection,
            {"selection": "Hello  世界\nsecond line", "app": "Safari", "bundleId": "com.apple.Safari"},
        )
        context = self.call_tool_ok(server, "get_context", {})
        self.assertEqual(set(context), {"app", "bundleId", "windowTitle", "selectionSummary", "recentInput"})
        self.assertEqual(context["app"], "Safari")
        self.assertEqual(context["bundleId"], "com.apple.Safari")
        self.assertEqual(context["windowTitle"], "Article Window")
        self.assertEqual(context["selectionSummary"], "Hello 世界 second line")
        self.assertEqual(context["recentInput"], "recent typing")
        serialized = json.dumps(context, ensure_ascii=False)
        self.assertNotIn(str(server.app.root), serialized)
        self.assertNotIn(str(self.tmp), serialized)

    def test_context_and_selection_length_caps(self):
        self.write_context(
            app="a" * 1000,
            bundleId="b" * 1000,
            windowTitle="w" * 1000,
            selection="s" * 50000,
            recentInput="r" * 9000,
        )
        server = self.start_server()
        selection = self.call_tool_ok(server, "get_selection", {})
        self.assertLessEqual(len(selection["selection"]), mcp.MAX_SELECTION_CHARS)
        self.assertTrue(selection["selection"].startswith("s"))
        self.assertLessEqual(len(selection["app"]), mcp.MAX_APP_CHARS)
        self.assertLessEqual(len(selection["bundleId"]), mcp.MAX_BUNDLE_ID_CHARS)
        context = self.call_tool_ok(server, "get_context", {})
        self.assertLessEqual(len(context["app"]), mcp.MAX_APP_CHARS)
        self.assertLessEqual(len(context["bundleId"]), mcp.MAX_BUNDLE_ID_CHARS)
        self.assertLessEqual(len(context["windowTitle"]), mcp.MAX_WINDOW_TITLE_CHARS)
        self.assertLessEqual(len(context["selectionSummary"]), mcp.MAX_SUMMARY_CHARS)
        self.assertLessEqual(len(context["recentInput"]), mcp.MAX_RECENT_INPUT_CHARS)

    def test_secure_input_suppresses_selection_and_recent_input(self):
        self.write_context(
            app="Login",
            bundleId="com.example.login",
            windowTitle="Password",
            selection="my password text",
            recentInput="p",
            secure=True,
        )
        server = self.start_server()
        selection = self.call_tool_ok(server, "get_selection", {})
        self.assertEqual(selection, {"selection": "", "app": "", "bundleId": ""})
        context = self.call_tool_ok(server, "get_context", {})
        self.assertEqual(set(context), {"app", "bundleId", "windowTitle", "selectionSummary", "recentInput"})
        for field in ("app", "bundleId", "windowTitle", "selectionSummary", "recentInput"):
            self.assertEqual(context[field], "", field)
        self.assertNotIn("my password text", json.dumps(context, ensure_ascii=False))
        self.assertNotIn("Password", json.dumps(context, ensure_ascii=False))

    def test_missing_or_malformed_context_file_fails_closed(self):
        missing = self.tmp / "missing-context.json"
        server = self.start_server(context_file=missing)
        selection = self.call_tool_ok(server, "get_selection", {})
        self.assertEqual(selection, {"selection": "", "app": "", "bundleId": ""})
        context = self.call_tool_ok(server, "get_context", {})
        self.assertEqual(
            context,
            {"app": "", "bundleId": "", "windowTitle": "", "selectionSummary": "", "recentInput": ""},
        )
        missing.write_text("{broken", encoding="utf-8")
        self.assertEqual(self.call_tool_ok(server, "get_selection", {})["selection"], "")
        _write_json(missing, ["not", "an", "object"])
        self.assertEqual(self.call_tool_ok(server, "get_selection", {})["selection"], "")

    def test_env_context_file_override(self):
        env_file = self.tmp / "env-context.json"
        self.write_context_at(env_file, selection="from env override", app="EnvApp")
        with mock.patch.dict(
            os.environ, {"YABOMISH_MCP_CONTEXT_FILE": str(env_file)}, clear=False
        ):
            server = self.start_server(context_file=None)
        selection = self.call_tool_ok(server, "get_selection", {})
        self.assertEqual(selection["selection"], "from env override")
        self.assertEqual(selection["app"], "EnvApp")

    def test_live_capture_disabled_is_empty(self):
        server = self.start_server(context_file=None, live_capture=False)
        self.assertEqual(
            self.call_tool_ok(server, "get_selection", {}),
            {"selection": "", "app": "", "bundleId": ""},
        )
        context = self.call_tool_ok(server, "get_context", {})
        self.assertEqual(context["selectionSummary"], "")
        self.assertEqual(context["recentInput"], "")

    def test_live_capture_parses_ttl_and_suppresses_secure_input(self):
        calls = []

        def fake_run(args, **kwargs):
            calls.append(args)
            if args[0] == "ioreg":
                return SimpleNamespace(
                    returncode=0,
                    stdout='"kCGSSessionSecureInputPID"=0\n',
                    stderr="",
                )
            if args[0] == "osascript":
                return SimpleNamespace(
                    returncode=0,
                    stdout="Safari\x1ecom.apple.Safari\x1eArticle\x1eLive selection\n",
                    stderr="",
                )
            raise AssertionError(args)

        with mock.patch.object(mcp.subprocess, "run", side_effect=fake_run), mock.patch.object(
            mcp.sys, "platform", "darwin"
        ):
            provider = mcp.ContextProvider(context_file="", live=True)
            snapshot = provider.snapshot()
            self.assertEqual(snapshot["app"], "Safari")
            self.assertEqual(snapshot["bundleId"], "com.apple.Safari")
            self.assertEqual(snapshot["windowTitle"], "Article")
            self.assertEqual(snapshot["selection"], "Live selection")
            self.assertEqual(snapshot["recentInput"], "")
            # Short TTL cache avoids repeated capture until it expires.
            count = len(calls)
            provider.snapshot()
            self.assertEqual(len(calls), count)

        times = iter([0.0, 0.5, 2.0])
        with mock.patch.object(
            mcp.ContextProvider, "_detect_secure_input", staticmethod(lambda: True)
        ), mock.patch.object(mcp.sys, "platform", "darwin"), mock.patch.object(
            mcp.subprocess, "run", side_effect=AssertionError("must not run osascript")
        ):
            provider2 = mcp.ContextProvider(context_file="", live=True, clock=lambda: next(times))
            secure_snapshot = provider2.snapshot()
        self.assertEqual(secure_snapshot["selection"], "")
        self.assertEqual(secure_snapshot["app"], "")
        self.assertTrue(secure_snapshot["secure"])
        # An unavailable/failing ioreg check also fails closed.
        with mock.patch.object(
            mcp.subprocess, "run", side_effect=FileNotFoundError("ioreg")
        ), mock.patch.object(mcp.sys, "platform", "darwin"):
            provider3 = mcp.ContextProvider(context_file="", live=True)
            self.assertEqual(provider3.snapshot()["selection"], "")
        with mock.patch.object(
            mcp.subprocess,
            "run",
            return_value=SimpleNamespace(returncode=1, stdout="", stderr=""),
        ), mock.patch.object(mcp.sys, "platform", "darwin"):
            provider4 = mcp.ContextProvider(context_file="", live=True)
            self.assertEqual(provider4.snapshot()["selection"], "")


class SearchVaultTests(ServerTestCase):
    def _populate(self):
        (self.vault / "Alpha Note.md").write_text(
            "---\nstatus: draft\n---\n\nBody mentions beta.\n", encoding="utf-8"
        )
        sub = self.vault / "sub"
        sub.mkdir()
        (sub / "Other.md").write_text(
            "# Other\n\nContains ALPHA in body.\n", encoding="utf-8"
        )
        (self.vault / "plain.txt").write_text("alpha text file", encoding="utf-8")
        hidden = self.vault / ".hidden"
        hidden.mkdir()
        (hidden / "secret.md").write_text("alpha hidden", encoding="utf-8")
        obsidian = self.vault / ".obsidian"
        obsidian.mkdir()
        (obsidian / "plugin.md").write_text("alpha plugin", encoding="utf-8")
        (self.vault / ".dotfile.md").write_text("alpha dotfile", encoding="utf-8")
        outside = self.tmp / "outside.md"
        outside.write_text("alpha outside", encoding="utf-8")
        os.symlink(str(outside), str(self.vault / "escape.md"))
        outside_dir = self.tmp / "outside-dir"
        outside_dir.mkdir()
        (outside_dir / "leak.md").write_text("outside leak alpha", encoding="utf-8")
        os.symlink(str(outside_dir), str(self.vault / "linkdir"))

    def test_search_casefold_title_and_fulltext_skips_unsafe_paths(self):
        self._populate()
        server = self.start_server()
        payload = self.call_tool_ok(server, "search_vault", {"query": "ALPHA"})
        paths = [item["path"] for item in payload["results"]]
        self.assertEqual(paths, ["Alpha Note.md", "sub/Other.md"])
        self.assertEqual(payload["count"], 2)
        for item in payload["results"]:
            self.assertEqual(set(item), {"path", "title", "snippet"})
            self.assertFalse(item["path"].startswith("/"))
            self.assertNotIn("..", item["path"].split("/"))
            self.assertLessEqual(len(item["snippet"]), mcp.MAX_SNIPPET_CHARS)
        serialized = json.dumps(payload, ensure_ascii=False)
        self.assertNotIn(str(server.app.root), serialized)
        self.assertNotIn(str(self.vault), serialized)
        self.assertNotIn("plain.txt", serialized)
        self.assertNotIn(".obsidian", serialized)
        self.assertNotIn(".hidden", serialized)
        self.assertNotIn("escape.md", serialized)
        self.assertNotIn("linkdir", serialized)
        # Title's file body text is searchable too.
        payload = self.call_tool_ok(server, "search_vault", {"query": "beta"})
        self.assertEqual([item["path"] for item in payload["results"]], ["Alpha Note.md"])
        self.assertIn("beta", payload["results"][0]["snippet"].lower())
        # Content unique to hidden/symlink targets is not found.
        for query in ("plugin", "outside", "dotfile", "hidden"):
            payload = self.call_tool_ok(server, "search_vault", {"query": query})
            self.assertEqual(payload["results"], [], query)

    def test_search_max_results_and_argument_validation(self):
        for index in range(1, 6):
            (self.vault / f"Common {index}.md").write_text(
                f"common body {index}", encoding="utf-8"
            )
        server = self.start_server()
        payload = self.call_tool_ok(
            server, "search_vault", {"query": "common", "max_results": 2}
        )
        self.assertEqual(len(payload["results"]), 2)
        self.assertLessEqual(payload["count"], 2)
        for bad in (
            {"query": ""},
            {"query": "   "},
            {"query": "x" * (mcp.MAX_QUERY_CHARS + 1)},
            {"query": "common", "max_results": 0},
            {"query": "common", "max_results": mcp.MAX_SEARCH_RESULTS + 1},
            {"query": "common", "max_results": True},
            {"query": "common", "max_results": "2"},
            {"query": 123},
            {"query": "common", "extra": "nope"},
        ):
            self.call_tool_error(server, "search_vault", bad, "invalid_arguments")

    def test_search_without_vault_is_structured_error(self):
        server = self.start_server(vault=None)
        self.call_tool_error(server, "search_vault", {"query": "x"}, "vault_unavailable")
        self.call_tool_error(
            server, "append_inbox", {"content": "hello"}, "vault_unavailable"
        )
        self.call_tool_error(
            server,
            "create_chart",
            {"data": {"labels": ["a"], "values": [1]}},
            "vault_unavailable",
        )


class AppendInboxTests(ServerTestCase):
    def test_append_creates_frontmatter_draft_and_never_overwrites(self):
        server = self.start_server(audit_log=True)
        content = "# Heading\n\nBody with [[Alpha Note]]."
        payload = self.call_tool_ok(
            server,
            "append_inbox",
            {
                "filename": "my-first-note.md",
                "title": "My Title: 測試",
                "content": content,
            },
        )
        self.assertEqual(payload["path"], "00-inbox/my-first-note.md")
        self.assertEqual(payload["status"], "draft")
        self.assertNotIn(str(server.app.root), json.dumps(payload, ensure_ascii=False))
        path = self.vault / "00-inbox" / "my-first-note.md"
        self.assertTrue(path.is_file())
        self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
        original = path.read_text(encoding="utf-8")
        self.assertTrue(original.startswith("---\n"))
        closing = original.index("\n---\n", 4)
        frontmatter = original[4:closing].splitlines()
        body = original[closing + len("\n---\n") :]
        self.assertIn("status: draft", frontmatter)
        self.assertTrue(any(line.startswith("title: ") for line in frontmatter))
        self.assertIn("My Title: 測試", original)
        self.assertTrue(any(line.startswith("created: ") for line in frontmatter))
        self.assertIn("source: yabomish-mcp", frontmatter)
        self.assertIn(content, body)

        # Second write to the same filename fails and leaves the first intact.
        self.call_tool_error(
            server,
            "append_inbox",
            {"filename": "my-first-note.md", "content": "replacement"},
            "already_exists",
        )
        self.assertEqual(path.read_text(encoding="utf-8"), original)
        self.assertEqual([p.name for p in (self.vault / "00-inbox").iterdir()], ["my-first-note.md"])

        # "00-inbox/name.md" form and generated filename form.
        payload = self.call_tool_ok(
            server,
            "append_inbox",
            {"filename": "00-inbox/explicit.md", "content": "explicit body"},
        )
        self.assertEqual(payload["path"], "00-inbox/explicit.md")
        self.assertTrue((self.vault / "00-inbox" / "explicit.md").is_file())
        payload = self.call_tool_ok(
            server,
            "append_inbox",
            {"title": "自動草稿 測試", "content": "generated filename body"},
        )
        self.assertRegex(payload["path"], r"^00-inbox/[^/]+\.md$")
        self.assertFalse(Path(payload["path"]).name.startswith("."))
        self.assertTrue((self.vault / payload["path"]).is_file())
        generated = (self.vault / payload["path"]).read_text(encoding="utf-8")
        self.assertIn("status: draft", generated)
        self.assertIn("generated filename body", generated)

    def test_append_rejects_unsafe_filenames_and_arguments(self):
        server = self.start_server()
        bad_names = (
            "../escape.md",
            "00-inbox/../escape.md",
            "00-inbox/./note.md",
            "/tmp/escape.md",
            "other/note.md",
            "00-inbox/sub/note.md",
            ".hidden.md",
            "00-inbox/.hidden.md",
            ".obsidian/note.md",
            "00-inbox\\evil.md",
            "note.txt",
            "00-inbox/.md",
            "00-inbox/foo:bar.md",
            "00-inbox/",
            "",
        )
        for name in bad_names:
            error = self.call_tool_error(
                server,
                "append_inbox",
                {"filename": name, "content": "body"},
                ("invalid_path", "invalid_arguments"),
            )
            self.assertIn("code", error)
            serialized = json.dumps(error, ensure_ascii=False)
            self.assertNotIn(str(self.vault), serialized)
        self.assertFalse((self.tmp / "escape.md").exists())
        self.assertFalse((self.vault / "escape.md").exists())
        self.assertFalse((self.vault / "other").exists())
        self.assertFalse((self.vault / ".obsidian").exists())
        self.assertFalse((self.vault / "00-inbox" / "sub").exists())

        for args in (
            {},
            {"content": ""},
            {"content": "   "},
            {"content": 123},
            {"content": "body", "filename": 123},
            {"content": "body", "title": "t\nwo lines"},
            {"content": "body", "title": "x" * (mcp.MAX_INBOX_TITLE_CHARS + 1)},
            {"content": "x" * (mcp.MAX_INBOX_CONTENT_BYTES + 1)},
            {"content": "body", "unknown": True},
        ):
            self.call_tool_error(server, "append_inbox", args, "invalid_arguments")

    def test_append_rejects_symlinked_inbox_and_target(self):
        outside = self.tmp / "outside-inbox"
        outside.mkdir()
        vault2 = self.tmp / "vault2"
        vault2.mkdir()
        os.symlink(str(outside), str(vault2 / "00-inbox"))
        server = self.start_server(vault=vault2)
        self.call_tool_error(
            server,
            "append_inbox",
            {"filename": "x.md", "content": "body"},
            "invalid_path",
        )
        self.assertFalse((outside / "x.md").exists())

        vault3 = self.tmp / "vault3"
        vault3.mkdir()
        inbox3 = vault3 / "00-inbox"
        inbox3.mkdir()
        outside_target = self.tmp / "outside-target.md"
        outside_target.write_text("KEEP", encoding="utf-8")
        os.symlink(str(outside_target), str(inbox3 / "evil.md"))
        server3 = self.start_server(vault=vault3)
        self.call_tool_error(
            server3,
            "append_inbox",
            {"filename": "evil.md", "content": "body"},
            "invalid_path",
        )
        self.assertEqual(outside_target.read_text(encoding="utf-8"), "KEEP")
        self.assertEqual([p.name for p in inbox3.iterdir()], ["evil.md"])

    def test_concurrent_append_same_filename_only_one_succeeds(self):
        server = self.start_server()
        barrier = threading.Barrier(2)

        def worker(index):
            barrier.wait(timeout=5)
            return self.rpc(
                server,
                "tools/call",
                {
                    "name": "append_inbox",
                    "arguments": {"filename": "race.md", "content": f"race {index}"},
                },
                request_id=index + 1,
            )

        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            futures = [pool.submit(worker, index) for index in range(2)]
            responses = [future.result(timeout=10) for future in futures]
        results = [response["result"] for response in responses]
        errors = [result for result in results if result["isError"]]
        successes = [result for result in results if not result["isError"]]
        self.assertEqual(len(successes), 1)
        self.assertEqual(len(errors), 1)
        self.assertEqual(errors[0]["structuredContent"]["error"]["code"], "already_exists")
        path = self.vault / "00-inbox" / "race.md"
        content = path.read_text(encoding="utf-8")
        self.assertTrue("race 0" in content or "race 1" in content)
        self.assertEqual([p.name for p in (self.vault / "00-inbox").iterdir()], ["race.md"])

    def test_fallback_write_failure_removes_partial_target(self):
        server = self.start_server()
        (self.vault / "00-inbox").mkdir()
        with mock.patch.object(mcp.os, "link", side_effect=OSError(errno.EPERM, "no link")), \
             mock.patch.object(mcp.os, "fsync", side_effect=OSError(errno.EIO, "fsync failed")):
            error = self.call_tool_error(
                server,
                "append_inbox",
                {"filename": "partial.md", "content": "body"},
                "write_failed",
            )
        self.assertEqual(error["code"], "write_failed")
        self.assertFalse((self.vault / "00-inbox" / "partial.md").exists())
        self.assertEqual(list((self.vault / "00-inbox").iterdir()), [])


class FakeRunnerMixin:
    def make_runner(
        self,
        vault,
        *,
        info_rc=0,
        info_exc=None,
        image_rc=0,
        image_exc=None,
        run_rc=0,
        run_exc=None,
        stdout=b'{"ok": true}\n',
        stderr=b"",
        create_output=True,
        output_bytes=b"PNGDATA",
    ):
        calls = []
        vault = Path(vault)

        def runner(args, **kwargs):
            calls.append((list(args), dict(kwargs)))
            if len(args) >= 2 and args[1] == "info":
                if info_exc is not None:
                    raise info_exc
                return SimpleNamespace(returncode=info_rc, stdout=b"", stderr=b"")
            if len(args) >= 3 and args[1] == "image" and args[2] == "inspect":
                if image_exc is not None:
                    raise image_exc
                return SimpleNamespace(returncode=image_rc, stdout=b"", stderr=b"")
            if len(args) >= 2 and args[1] == "rm":
                return SimpleNamespace(returncode=0, stdout=b"", stderr=b"")
            if run_exc is not None:
                raise run_exc
            if create_output and run_rc == 0:
                try:
                    output_arg = args[args.index("--output") + 1]
                except (ValueError, IndexError):
                    return SimpleNamespace(
                        returncode=2,
                        stdout=b"",
                        stderr=b'{"ok": false, "error": {"code": "invalid_arguments", "message": "missing output"}}',
                    )
                if output_arg.startswith("/vault/"):
                    local = vault / output_arg[len("/vault/") :]
                    local.parent.mkdir(parents=True, exist_ok=True)
                    local.write_bytes(output_bytes)
            return SimpleNamespace(returncode=run_rc, stdout=stdout, stderr=stderr)

        return runner, calls


class CreateChartTests(FakeRunnerMixin, ServerTestCase):
    def test_hardened_command_args_markdown_and_docker_check(self):
        runner, calls = self.make_runner(self.vault)
        server = self.start_server(runner=runner)
        data = {"labels": ["A", "B"], "values": [1, 2]}
        payload = self.call_tool_ok(
            server,
            "create_chart",
            {
                "type": "bar",
                "data": data,
                "output": "chart.png",
                "title": "Chart Title",
                "x_label": "X",
                "y_label": "Y",
                "width": 10,
                "height": 5,
                "dpi": 200,
                "theme": "dark",
            },
        )
        self.assertEqual(payload["path"], "attachments/chart.png")
        self.assertEqual(payload["markdown"], "![[chart.png]]")
        self.assertEqual(payload["format"], "png")
        self.assertEqual(payload["type"], "bar")
        self.assertEqual(payload["bytes"], len(b"PNGDATA"))
        self.assertNotIn(str(server.app.root), json.dumps(payload, ensure_ascii=False))

        self.assertEqual(len(calls), 3)
        info_args, info_kwargs = calls[0]
        self.assertEqual(info_args, ["docker", "info"])
        self.assertEqual(info_kwargs["timeout"], mcp.DOCKER_INFO_TIMEOUT)
        self.assertFalse(info_kwargs.get("shell", False))
        image_args, image_kwargs = calls[1]
        self.assertEqual(image_args, ["docker", "image", "inspect", "yabomish/tools"])
        self.assertEqual(image_kwargs["timeout"], mcp.DOCKER_INFO_TIMEOUT)
        run_args, run_kwargs = calls[2]
        self.assertIsInstance(run_args, list)
        self.assertEqual(run_args[:2], ["docker", "run"])
        for flag, value in (
            ("--tmpfs", "/tmp:rw,nosuid,nodev,size=256m"),
            ("--cap-drop", "ALL"),
            ("--security-opt", "no-new-privileges"),
            ("--network", "none"),
            ("--memory", "512m"),
            ("--cpus", "1"),
            ("--pids-limit", "128"),
            ("--user", f"{os.getuid()}:{os.getgid()}"),
            ("--type", "bar"),
            ("--output", "/vault/attachments/chart.png"),
            ("--data", "-"),
            ("--title", "Chart Title"),
            ("--x-label", "X"),
            ("--y-label", "Y"),
            ("--width", "10.0"),
            ("--height", "5.0"),
            ("--dpi", "200"),
            ("--theme", "dark"),
        ):
            self.assertIn(flag, run_args, flag)
            self.assertEqual(run_args[run_args.index(flag) + 1], value, flag)
        for flag in ("--rm", "--read-only", "--pull=never", "-i"):
            self.assertIn(flag, run_args)
        image_index = run_args.index("yabomish/tools")
        self.assertLess(run_args.index("-i"), image_index, "-i must be a docker run option before image")
        self.assertGreater(run_args.index("--data"), image_index, "--data belongs to chart.py")
        self.assertIn("--name", run_args)
        self.assertTrue(run_args[run_args.index("--name") + 1].startswith("yabomish-tools-"))
        self.assertEqual(
            run_args[run_args.index("-v") + 1], f"{server.app.root}:/vault:rw"
        )
        mount_index = run_args.index("-v")
        self.assertEqual(
            run_args[mount_index + 2 : mount_index + 5],
            ["yabomish/tools", "python", "chart.py"],
        )
        self.assertNotIn("--privileged", run_args)
        self.assertNotIn("-c", run_args)
        self.assertEqual(run_kwargs["timeout"], mcp.CHART_TIMEOUT)
        self.assertFalse(run_kwargs.get("shell", False))
        self.assertEqual(run_kwargs["input"], json.dumps(
            data, ensure_ascii=False, separators=(",", ":")
        ).encode("utf-8"))
        self.assertTrue((server.app.root / "attachments" / "chart.png").is_file())

    def test_csv_input_svg_output_and_default_output(self):
        csv_dir = self.vault / "00-inbox"
        csv_dir.mkdir()
        (csv_dir / "data.csv").write_text("label,value\nA,1\nB,2\n", encoding="utf-8")
        runner, calls = self.make_runner(self.vault)
        server = self.start_server(runner=runner)
        payload = self.call_tool_ok(
            server,
            "create_chart",
            {
                "type": "line",
                "input": "00-inbox/data.csv",
                "output": "attachments/report.svg",
            },
        )
        self.assertEqual(payload["path"], "attachments/report.svg")
        self.assertEqual(payload["markdown"], "![[report.svg]]")
        self.assertEqual(payload["format"], "svg")
        run_args = calls[2][0]
        self.assertIn("--input", run_args)
        self.assertEqual(run_args[run_args.index("--input") + 1], "/vault/00-inbox/data.csv")
        self.assertNotIn("--data", run_args)
        self.assertEqual(run_args[run_args.index("--output") + 1], "/vault/attachments/report.svg")
        self.assertIsNone(calls[2][1]["input"])

        # Generated output name when omitted.
        payload = self.call_tool_ok(
            server,
            "create_chart",
            {"data": {"labels": ["A"], "values": [1]}},
        )
        self.assertRegex(payload["path"], r"^attachments/chart-[^/]+\.png$")
        self.assertTrue(payload["markdown"].startswith("![["))
        self.assertTrue(payload["markdown"].endswith("]]"))
        self.assertTrue((server.app.root / payload["path"]).is_file())

    def test_argument_validation_runs_before_docker(self):
        runner, calls = self.make_runner(self.vault)
        server = self.start_server(runner=runner)
        (self.vault / "00-inbox").mkdir()
        (self.vault / "00-inbox" / "data.csv").write_text("a,b\n1,2\n", encoding="utf-8")
        good_output = "attachments/out.png"
        cases = [
            {"type": "radar", "data": {"labels": ["A"], "values": [1]}},
            {"type": "bar"},  # neither data nor input
            {"type": "bar", "data": {}, "input": "00-inbox/data.csv"},
            {"type": "bar", "data": [1, 2]},
            {"type": "bar", "data": {"labels": ["A"], "values": [1]}, "unknown": 1},
            {"type": "bar", "data": {}, "title": "x" * 201},
            {"type": "bar", "data": {}, "title": 7},
            {"type": "bar", "data": {}, "x_label": "x" * 201},
            {"type": "bar", "data": {}, "y_label": 7},
            {"type": "bar", "data": {}, "width": 1.9},
            {"type": "bar", "data": {}, "width": True},
            {"type": "bar", "data": {}, "height": 0.5},
            {"type": "bar", "data": {}, "height": 30.1},
            {"type": "bar", "data": {}, "dpi": 71},
            {"type": "bar", "data": {}, "dpi": 601},
            {"type": "bar", "data": {}, "dpi": 150.5},
            {"type": "bar", "data": {}, "dpi": True},
            {"type": "bar", "data": {}, "width": 30, "height": 30, "dpi": 600},
            {"type": "bar", "data": {}, "width": 10 ** 400},
            {"type": "bar", "data": {}, "theme": "neon"},
            {"type": "bar", "data": {}, "output": "../x.png"},
            {"type": "bar", "data": {}, "output": "attachments/../x.png"},
            {"type": "bar", "data": {}, "output": "/tmp/x.png"},
            {"type": "bar", "data": {}, "output": "other/x.png"},
            {"type": "bar", "data": {}, "output": "attachments/sub/x.png"},
            {"type": "bar", "data": {}, "output": "attachments/.hidden.png"},
            {"type": "bar", "data": {}, "output": "attachments/x.jpg"},
            {"type": "bar", "data": {}, "output": "attachments/x.PNG"},
            {"type": "bar", "data": {}, "output": "attachments/foo:bar.png"},
            {"type": "pie", "input": "00-inbox/missing.csv"},
            {"type": "bar", "input": "../x.csv"},
            {"type": "bar", "input": "/tmp/x.csv"},
            {"type": "bar", "input": "00-inbox/data.txt"},
            {"type": "bar", "input": ".obsidian/data.csv"},
            {"type": "bar", "input": ".hidden/data.csv"},
            {"type": "bar", "input": "00-inbox/../data.csv"},
            {"type": "bar", "input": "00-inbox\\data.csv"},
            {"type": "scatter", "input": "00-inbox/data.csv"},
            {"type": "histogram", "input": "00-inbox/data.csv"},
        ]
        for arguments in cases:
            error = self.call_tool_error(
                server,
                "create_chart",
                arguments,
                ("invalid_arguments", "invalid_path", "not_found"),
            )
            self.assertNotIn(str(server.app.root), json.dumps(error, ensure_ascii=False))
        self.assertEqual(calls, [], "validation failures must not touch Docker")

    def test_csv_symlink_and_hidden_inputs_rejected(self):
        outside_csv = self.tmp / "outside.csv"
        outside_csv.write_text("a,b\n1,2\n", encoding="utf-8")
        os.symlink(str(outside_csv), str(self.vault / "link.csv"))
        (self.vault / ".hidden").mkdir()
        (self.vault / ".hidden" / "data.csv").write_text("a,b\n1,2\n", encoding="utf-8")
        runner, calls = self.make_runner(self.vault)
        server = self.start_server(runner=runner)
        for path in ("link.csv", ".hidden/data.csv", ".obsidian/data.csv"):
            self.call_tool_error(
                server,
                "create_chart",
                {"input": path, "output": "attachments/x.png"},
                "invalid_path",
            )
        self.assertEqual(calls, [])

    def test_output_symlink_parent_rejected(self):
        attachments = self.vault / "attachments"
        attachments.mkdir()
        outside = self.tmp / "outside-attach"
        outside.mkdir()
        # Replace attachments with a symlink to outside.
        os.rmdir(attachments)
        os.symlink(str(outside), str(attachments))
        runner, calls = self.make_runner(self.vault)
        server = self.start_server(runner=runner)
        self.call_tool_error(
            server,
            "create_chart",
            {"data": {"labels": ["A"], "values": [1]}, "output": "attachments/x.png"},
            "invalid_path",
        )
        self.assertEqual(calls, [])

    def test_docker_unavailable_returns_structured_error(self):
        for kwargs in (
            {"info_rc": 1},
            {"info_exc": FileNotFoundError("docker")},
            {"info_exc": subprocess.TimeoutExpired(["docker", "info"], 3)},
        ):
            runner, calls = self.make_runner(self.vault, **kwargs)
            server = self.start_server(runner=runner)
            error = self.call_tool_error(
                server,
                "create_chart",
                {
                    "type": "bar",
                    "data": {"labels": ["A"], "values": [1]},
                    "output": "attachments/no-docker.png",
                },
                "docker_unavailable",
            )
            self.assertNotIn(str(server.app.root), json.dumps(error, ensure_ascii=False))
            self.assertEqual(len(calls), 1)
            self.assertEqual(calls[0][0], ["docker", "info"])
            self.assertEqual(calls[0][1]["timeout"], 3)
            self.assertFalse((self.vault / "attachments" / "no-docker.png").exists())
        # Docker daemon up but local yabomish/tools image missing: no implicit pull.
        runner, calls = self.make_runner(self.vault, image_rc=1)
        server = self.start_server(runner=runner)
        error = self.call_tool_error(
            server,
            "create_chart",
            {
                "type": "bar",
                "data": {"labels": ["A"], "values": [1]},
                "output": "attachments/no-image.png",
            },
            "docker_unavailable",
        )
        self.assertIn("image", error["message"])
        self.assertEqual(len(calls), 2)
        self.assertEqual(calls[0][0], ["docker", "info"])
        self.assertEqual(calls[1][0], ["docker", "image", "inspect", "yabomish/tools"])
        self.assertFalse((self.vault / "attachments" / "no-image.png").exists())

    def test_chart_failures_are_sanitized_and_structured(self):
        # Structured chart.py validation error with a host path in the message.
        runner, _ = self.make_runner(
            self.vault,
            run_rc=2,
            stderr=(
                b'{"ok": false, "error": {"code": "invalid_data", '
                b'"message": "bad data at ' + str(self.vault).encode() + b'/secret"}}\n'
            ),
        )
        server = self.start_server(runner=runner)
        args = {
            "type": "bar",
            "data": {"labels": ["A"], "values": [1]},
            "output": "attachments/fail.png",
        }
        error = self.call_tool_error(server, "create_chart", args, "invalid_data")
        self.assertIn("<path>", error["message"])
        self.assertNotIn(str(self.vault), error["message"])

        # Non-JSON stderr still becomes a bounded structured error.
        runner, _ = self.make_runner(
            self.vault,
            run_rc=1,
            stderr=b"fatal: /Users/someone/private/path failed",
        )
        server = self.start_server(runner=runner)
        error = self.call_tool_error(server, "create_chart", args, "chart_failed")
        self.assertNotIn("/Users/someone", error["message"])
        self.assertIn("<path>", error["message"])

        # Timeout forces cleanup of the named container.
        runner, timeout_calls = self.make_runner(
            self.vault, run_exc=subprocess.TimeoutExpired(["docker"], 60)
        )
        server = self.start_server(runner=runner)
        self.call_tool_error(server, "create_chart", args, "chart_timeout")
        self.assertTrue(any(call[0][:3] == ["docker", "rm", "-f"] for call in timeout_calls))

        # Success exit without the actual output file.
        runner, _ = self.make_runner(self.vault, create_output=False)
        server = self.start_server(runner=runner)
        self.call_tool_error(server, "create_chart", args, "chart_failed")

        # Invalid stdout JSON.
        runner, _ = self.make_runner(self.vault, stdout=b"not json\n")
        server = self.start_server(runner=runner)
        self.call_tool_error(server, "create_chart", args, "chart_failed")

        # Output path replaced by a symlink after rendering.
        outside = self.tmp / "outside.png"
        outside.write_bytes(b"OUTSIDE")

        def symlink_runner(args, **kwargs):
            if len(args) >= 2 and args[1] == "info":
                return SimpleNamespace(returncode=0, stdout=b"", stderr=b"")
            if len(args) >= 3 and args[1] == "image" and args[2] == "inspect":
                return SimpleNamespace(returncode=0, stdout=b"", stderr=b"")
            out = Path(server.app.root) / "attachments" / "evil.png"
            out.parent.mkdir(parents=True, exist_ok=True)
            os.symlink(str(outside), str(out))
            return SimpleNamespace(returncode=0, stdout=b'{"ok": true}\n', stderr=b"")

        server = self.start_server(runner=symlink_runner)
        self.call_tool_error(
            server,
            "create_chart",
            {
                "type": "bar",
                "data": {"labels": ["A"], "values": [1]},
                "output": "attachments/evil.png",
            },
            "chart_failed",
        )


class AuditTests(FakeRunnerMixin, ServerTestCase):
    def test_audit_log_0600_records_only_tool_time_result(self):
        audit = self.tmp / "audit.jsonl"
        audit.touch()
        os.chmod(audit, 0o644)
        self.write_context(
            selection="TOP-SECRET-SELECTION",
            recentInput="SECRET-RECENT-INPUT",
            windowTitle="SECRET-WINDOW-TITLE",
        )
        (self.vault / "alpha.md").write_text("alpha body", encoding="utf-8")
        runner, _ = self.make_runner(self.vault, info_rc=1)
        server = self.start_server(audit_log=audit, runner=runner)
        self.assertEqual(stat.S_IMODE(audit.stat().st_mode), 0o600)

        self.call_tool_ok(server, "get_selection", {})
        self.call_tool_ok(server, "get_context", {})
        self.call_tool_ok(server, "search_vault", {"query": "alpha"})
        self.call_tool_ok(
            server,
            "append_inbox",
            {"filename": "audit-note.md", "content": "SECRET-DRAFT-BODY"},
        )
        self.call_tool_error(
            server,
            "append_inbox",
            {"filename": "audit-note.md", "content": "SECRET-DRAFT-BODY-2"},
            "already_exists",
        )
        self.call_tool_error(
            server, "search_vault", {"query": "   "}, "invalid_arguments"
        )
        self.call_tool_error(
            server,
            "create_chart",
            {"data": {"labels": ["A"], "values": [1]}, "output": "attachments/a.png"},
            "docker_unavailable",
        )
        self.call_tool_ok(server, "get_selection", {})

        self.assertEqual(stat.S_IMODE(audit.stat().st_mode), 0o600)
        raw = audit.read_text(encoding="utf-8")
        for secret in (
            "TOP-SECRET-SELECTION",
            "SECRET-RECENT-INPUT",
            "SECRET-WINDOW-TITLE",
            "SECRET-DRAFT-BODY",
            str(self.vault),
            "00-inbox",
            "alpha body",
        ):
            self.assertNotIn(secret, raw)
        entries = [json.loads(line) for line in raw.splitlines() if line.strip()]
        self.assertEqual(
            [(entry["tool"], entry["result"]) for entry in entries],
            [
                ("get_selection", "ok"),
                ("get_context", "ok"),
                ("search_vault", "ok"),
                ("append_inbox", "ok"),
                ("append_inbox", "already_exists"),
                ("search_vault", "invalid_arguments"),
                ("create_chart", "docker_unavailable"),
                ("get_selection", "ok"),
            ],
        )
        for entry in entries:
            self.assertEqual(set(entry), {"time", "tool", "result"})
            self.assertTrue(entry["time"].endswith("Z"))
            self.assertRegex(entry["time"], r"^\d{4}-\d{2}-\d{2}T")

    def test_unknown_tool_audited_without_reflecting_name(self):
        audit = self.tmp / "audit-unknown.jsonl"
        server = self.start_server(audit_log=audit)
        response = self.rpc(
            server,
            "tools/call",
            {"name": "SECRET-TOOL-NAME", "arguments": {}},
        )
        self.assertEqual(response["error"]["data"]["code"], "unknown_tool")
        raw = audit.read_text(encoding="utf-8")
        self.assertNotIn("SECRET-TOOL-NAME", raw)
        entry = json.loads(raw.splitlines()[0])
        self.assertEqual(entry["tool"], "unknown")
        self.assertEqual(entry["result"], "unknown_tool")
        self.assertEqual(set(entry), {"time", "tool", "result"})


class EndToEndFlowTests(ServerTestCase):
    def test_localhost_jsonrpc_selection_context_search_append_review(self):
        (self.vault / "Alpha Note.md").write_text(
            "# Alpha Note\n\nExisting note body about alpha.\n", encoding="utf-8"
        )
        self.write_context(
            app="Notes",
            bundleId="com.example.notes",
            windowTitle="Research",
            selection="需要整理的選取文字",
            recentInput="",
        )
        audit = self.tmp / "flow-audit.jsonl"
        server = self.start_server(audit_log=audit)

        init = self.rpc(
            server,
            "initialize",
            {"protocolVersion": "2025-03-26", "capabilities": {}, "clientInfo": {"name": "flow", "version": "1"}},
        )
        self.assertEqual(init["result"]["protocolVersion"], "2025-03-26")
        status, _, raw = self.notify(server, "notifications/initialized")
        self.assertEqual(status, 202)
        tools = self.rpc(server, "tools/list", {})["result"]["tools"]
        self.assertEqual({tool["name"] for tool in tools}, set(mcp.TOOL_NAMES))

        selection = self.call_tool_ok(server, "get_selection", {})
        self.assertEqual(selection["selection"], "需要整理的選取文字")
        context = self.call_tool_ok(server, "get_context", {})
        self.assertEqual(context["app"], "Notes")
        self.assertIn("需要整理的選取文字", context["selectionSummary"])

        search = self.call_tool_ok(server, "search_vault", {"query": "alpha"})
        self.assertEqual(search["results"][0]["path"], "Alpha Note.md")
        self.assertEqual(search["results"][0]["title"], "Alpha Note")

        draft_content = (
            "# 整理\n\n"
            "來自選取：需要整理的選取文字\n\n"
            "相關既有 note：[[Alpha Note]]\n"
        )
        appended = self.call_tool_ok(
            server,
            "append_inbox",
            {"filename": "review-draft.md", "title": "Review Draft", "content": draft_content},
        )
        self.assertEqual(appended["path"], "00-inbox/review-draft.md")

        # Review-like read: find the newly created draft through search and read it.
        review_search = self.call_tool_ok(server, "search_vault", {"query": "Review Draft"})
        self.assertIn("00-inbox/review-draft.md", [item["path"] for item in review_search["results"]])
        saved = (self.vault / "00-inbox" / "review-draft.md").read_text(encoding="utf-8")
        self.assertTrue(saved.startswith("---\n"))
        self.assertIn("status: draft", saved.split("\n---\n", 1)[0])
        self.assertIn("[[Alpha Note]]", saved)
        self.assertEqual(stat.S_IMODE((self.vault / "00-inbox" / "review-draft.md").stat().st_mode), 0o600)

        all_responses = json.dumps([init, selection, context, search, appended, review_search], ensure_ascii=False)
        self.assertNotIn(str(server.app.root), all_responses)
        self.assertNotIn(str(self.vault), all_responses)
        audit_raw = audit.read_text(encoding="utf-8")
        self.assertNotIn("需要整理的選取文字", audit_raw)
        self.assertNotIn("review-draft.md", audit_raw)
        self.assertEqual(json.loads(audit_raw.splitlines()[0])["result"], "ok")


class SubprocessCLITests(ServerTestCase):
    def _start_subprocess(
        self,
        *,
        token=None,
        context_file=None,
        path_override=None,
        audit_log=None,
    ):
        env = os.environ.copy()
        env.pop("YABOMISH_MCP_CONTEXT_FILE", None)
        if context_file is not None:
            env["YABOMISH_MCP_CONTEXT_FILE"] = str(context_file)
        if path_override is not None:
            env["PATH"] = str(path_override)
        argv = [sys.executable, str(SCRIPT), "--port", "0", "--vault", str(self.vault)]
        if token is not None:
            argv.extend(["--token", token])
        if audit_log is not None:
            argv.extend(["--audit-log", str(audit_log)])
        proc = subprocess.Popen(
            argv,
            cwd=str(ROOT),
            env=env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        self.addCleanup(self._stop_subprocess, proc)
        ready, _, _ = select.select([proc.stdout], [], [], 5)
        if not ready:
            self._stop_subprocess(proc)
            self.fail(f"subprocess did not become ready: {proc.stderr.read() if proc.stderr else ''}")
        line = proc.stdout.readline()
        try:
            info = json.loads(line)
        except ValueError:
            self.fail(f"unexpected startup line: {line!r} stderr={proc.stderr.read() if proc.stderr else ''}")
        self.assertTrue(info["ok"])
        self.assertEqual(info["host"], "127.0.0.1")
        self.assertGreater(info["port"], 0)
        self.assertNotIn(str(self.vault), line)
        return SimpleNamespace(port=info["port"], host=info["host"], proc=proc)

    @staticmethod
    def _stop_subprocess(proc):
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=5)
        for stream in (proc.stdout, proc.stderr):
            if stream is not None:
                try:
                    stream.close()
                except OSError:
                    pass

    def test_cli_token_env_is_supported(self):
        token = "env-tunnel-token"
        env = os.environ.copy()
        env.pop("YABOMISH_MCP_CONTEXT_FILE", None)
        env["YABOMISH_MCP_TOKEN"] = token
        proc = subprocess.Popen(
            [sys.executable, str(SCRIPT), "--port", "0", "--vault", str(self.vault)],
            cwd=str(ROOT),
            env=env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        self.addCleanup(self._stop_subprocess, proc)
        ready, _, _ = select.select([proc.stdout], [], [], 5)
        self.assertTrue(ready)
        info = json.loads(proc.stdout.readline())
        server = SimpleNamespace(port=info["port"], host=info["host"], proc=proc)
        status, _, raw = self.rpc_raw(
            server, {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}}
        )
        self.assertEqual(status, 401)
        response = self.rpc(server, "initialize", {}, token=token)
        self.assertEqual(response["result"]["serverInfo"]["name"], mcp.SERVICE_NAME)

    def test_cli_token_healthz_ephemeral_port_and_notification(self):
        token = "cli-tunnel-token"
        server = self._start_subprocess(token=token, context_file=self.context_file)
        status, headers, raw = self.request(server, "GET", "/healthz")
        self.assertEqual(status, 200)
        self.assertEqual(headers.get("Content-Type"), "application/json")
        self.assertEqual(json.loads(raw)["service"], mcp.SERVICE_NAME)
        self.assertNotIn(str(self.vault), raw.decode())
        status, headers, raw = self.rpc_raw(
            server, {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}}
        )
        self.assertEqual(status, 401)
        self.assertNotIn(token, raw.decode())
        status, _, raw = self.rpc_raw(
            server,
            {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}},
            token="wrong",
        )
        self.assertEqual(status, 401)
        response = self.rpc(server, "initialize", {}, token=token)
        self.assertEqual(response["result"]["protocolVersion"], mcp.LATEST_PROTOCOL_VERSION)
        selection = self.call_tool_ok(server, "get_selection", {}, token=token)
        self.assertEqual(selection["selection"], "Selected text")
        status, _, raw = self.notify(server, "notifications/initialized", token=token)
        self.assertEqual(status, 202)
        self.assertEqual(raw, b"")

    def test_cli_create_chart_docker_unavailable_with_empty_path(self):
        empty_bin = self.tmp / "empty-bin"
        empty_bin.mkdir()
        audit = self.tmp / "cli-audit.jsonl"
        server = self._start_subprocess(
            context_file=self.context_file,
            path_override=empty_bin,
            audit_log=audit,
        )
        response = self.rpc(server, "initialize", {})
        self.assertIn("result", response)
        args = {
            "type": "bar",
            "data": {"labels": ["A"], "values": [1]},
            "output": "attachments/no-docker.png",
        }
        error = self.call_tool_error(server, "create_chart", args, "docker_unavailable")
        self.assertNotIn(str(self.vault), json.dumps(error, ensure_ascii=False))
        self.assertNotIn(str(self.vault), error["message"])
        self.assertFalse((self.vault / "attachments" / "no-docker.png").exists())
        entries = [json.loads(line) for line in audit.read_text(encoding="utf-8").splitlines() if line]
        self.assertEqual(entries[-1]["tool"], "create_chart")
        self.assertEqual(entries[-1]["result"], "docker_unavailable")
        self.assertNotIn("Selected text", audit.read_text(encoding="utf-8"))


class AppIntegrationSourceTests(unittest.TestCase):
    """Source-level contract for #107 App/Prefs/UI/sidecar/bundling integration."""

    def read(self, rel):
        return (ROOT / rel).read_text(encoding="utf-8")

    def test_prefs_keys_exist_in_im_snapshot_and_store(self):
        im_prefs = self.read("YabomishIM/Sources/Prefs.swift")
        im_mcp = self.read("YabomishIM/Sources/Prefs+MCP.swift")
        store = self.read("YabomishPrefs/Sources/PrefsStore+MCP.swift")
        for key in ("mcpEnabled", "mcpPort", "mcpVaultPath"):
            self.assertIn(f'forKey: "{key}"', im_prefs)
            self.assertIn(f'forKey: "{key}"', im_mcp)
            self.assertIn(f'forKey: "{key}"', store)
        self.assertIn("1024...65535", im_prefs)
        self.assertIn("1024...65535", im_mcp)
        self.assertIn("1024...65535", store)
        self.assertIn("8080", store)

    def test_appdelegate_manages_sidecar_on_lifecycle_not_typing(self):
        delegate = self.read("YabomishIM/Sources/AppDelegate.swift")
        self.assertIn("McpSidecarController.shared.startObserving()", delegate)
        self.assertIn("McpSidecarController.shared.activate()", delegate)
        self.assertIn("McpSidecarController.shared.shutdown()", delegate)
        self.assertIn("applicationWillTerminate", delegate)
        self.assertIn("com.yabomish.prefsChanged", delegate)
        sidecar = self.read("YabomishIM/Sources/McpSidecarController.swift")
        planner = self.read("YabomishIM/Sources/Shared/McpSidecarPlanner.swift")
        for needle in (
            "/usr/bin/env",
            '"python3"',
            "mcp_audit.jsonl",
            "yabomish_mcp.py",
            "127.0.0.1",
            "com.apple.screenIsLocked",
            "terminate()",
            "arguments(",
        ):
            self.assertIn(needle, sidecar)
        for needle in ('"--vault"', '"--parent-pid"', '"--audit-log"', '"--port"'):
            self.assertIn(needle, planner)

    def test_input_tab_exposes_mcp_section_and_ui_controls(self):
        input_tab = self.read("YabomishPrefs/Sources/InputTab.swift")
        self.assertIn("McpSettingsSection(store: store)", input_tab)
        ui = self.read("YabomishPrefs/Sources/McpSettingsSection.swift")
        for needle in (
            "mcpEnabled",
            "mcpPort",
            "mcpVaultPath",
            "NSOpenPanel",
            "http://localhost:",
            "/mcp",
            "mcpServers",
            "NSPasteboard",
            "tunnel",
            "127.0.0.1",
            "python3",
            "yabomish_mcp.py",
        ):
            self.assertIn(needle, ui)

    def test_build_scripts_bundle_helper_into_im_resources(self):
        for rel in ("yabomish.sh", "tools/release.sh"):
            text = self.read(rel)
            self.assertIn('tools/yabomish_mcp.py', text)
            self.assertIn('Contents/Resources/', text)


if __name__ == "__main__":
    unittest.main(verbosity=2)
