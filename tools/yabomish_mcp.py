#!/usr/bin/env python3
"""Yabomish local MCP helper (issue #107).

A standalone, stdlib-only, localhost-only MCP server that exposes a small
whitelist of tools to a local agent:

    get_selection, get_context, search_vault, append_inbox, create_chart

Transport is MCP Streamable HTTP with JSON-RPC 2.0 on ``POST /mcp`` and a
JSON ``GET /healthz`` probe.  The helper is intentionally a building block:
the app/menu integration that starts and stops it is not part of this file.

Safety notes:
- binds only 127.0.0.1 (no --host option);
- optional ``--token`` bearer auth for tunnels;
- vault access is rooted at a single ``--vault`` directory and rejects
  traversal, hidden paths, .obsidian and symlink escapes;
- ``append_inbox`` only writes new drafts under ``00-inbox/*.md`` with
  ``status: draft`` frontmatter, atomically and without overwriting;
- ``create_chart`` runs the hardened Docker command with an args list and
  no shell, after a bounded ``docker info`` check, and never starts Docker;
- selection/context text is never written to the audit log, and responses
  never include host absolute paths or credentials.
"""

from __future__ import annotations

import argparse
import errno
import hmac
import json
import math
import os
import re
import secrets
import subprocess
import sys
import tempfile
import threading
import time
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Callable, Optional
from urllib.parse import urlsplit

HOST = "127.0.0.1"
DEFAULT_PORT = 8765
SERVICE_NAME = "yabomish-mcp"
SERVICE_VERSION = "0.1.0"
SUPPORTED_PROTOCOL_VERSIONS = ("2025-06-18", "2025-03-26", "2024-11-05")
LATEST_PROTOCOL_VERSION = SUPPORTED_PROTOCOL_VERSIONS[0]

MAX_REQUEST_BYTES = 2 * 1024 * 1024
MAX_CONTEXT_FILE_BYTES = 256 * 1024
MAX_SELECTION_CHARS = 20_000
MAX_SUMMARY_CHARS = 240
MAX_RECENT_INPUT_CHARS = 2_000
MAX_APP_CHARS = 120
MAX_BUNDLE_ID_CHARS = 200
MAX_WINDOW_TITLE_CHARS = 300

MAX_QUERY_CHARS = 200
MAX_SEARCH_RESULTS = 50
DEFAULT_SEARCH_RESULTS = 10
MAX_SEARCH_FILES = 5_000
MAX_SEARCH_FILE_BYTES = 512 * 1024
MAX_SNIPPET_CHARS = 240

MAX_INBOX_TITLE_CHARS = 200
MAX_INBOX_CONTENT_BYTES = 512 * 1024
MAX_FILENAME_CHARS = 120

CHART_TYPES = ("bar", "line", "pie", "scatter", "histogram")
CHART_THEMES = ("light", "dark")
CHART_TEXT_MAX = 200
CHART_JSON_MAX_BYTES = 1024 * 1024
CHART_CSV_MAX_BYTES = 1024 * 1024
CHART_IMAGE = "yabomish/tools"
DOCKER_INFO_TIMEOUT = 3
CHART_TIMEOUT = 60
DOCKER_MEMORY = "512m"
DOCKER_CPUS = "1"
DOCKER_PIDS_LIMIT = "128"
DOCKER_TMPFS = "/tmp:rw,nosuid,nodev,size=256m"
LIVE_CONTEXT_TTL = 1.0

TOOL_NAMES = (
    "get_selection",
    "get_context",
    "search_vault",
    "append_inbox",
    "create_chart",
)

_CONTROL_RE = re.compile(r"[\x00-\x1f\x7f]")
_CONTROL_OR_NEWLINE_RE = re.compile(r"[\x00-\x1f\x7f]")
_BAD_FILENAME_CHARS = set('/\\:*?"<>|')
# Redact absolute POSIX paths from free-form error text while leaving URLs alone.
_ABSOLUTE_PATH_RE = re.compile(r"(?<![\w/])/(?!/)[^\s\"'`<>|,;:()\[\]{}]+")
_SAFE_CODE_RE = re.compile(r"^[a-z0-9_]{1,64}$")


# ---------------------------------------------------------------------------
# Errors and small helpers


class ConfigError(Exception):
    """Startup configuration failure (reported as structured JSON by CLI)."""

    def __init__(self, code: str, message: str):
        super().__init__(message)
        self.code = code
        self.message = message


class ToolError(Exception):
    """Structured tool failure returned to the MCP client."""

    def __init__(self, code: str, message: str):
        super().__init__(message)
        self.code = code
        self.message = message


class JsonRpcError(Exception):
    """JSON-RPC protocol error."""

    def __init__(self, code: int, message: str, data: Optional[dict] = None):
        super().__init__(message)
        self.code = code
        self.message = message
        self.data = data


def _utc_now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


def _utc_stamp() -> str:
    return datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")


def _cap_text(value: str, limit: int) -> str:
    if limit <= 0:
        return ""
    if len(value) <= limit:
        return value
    return value[: limit - 1] + "…"


def sanitize_text(value: Any, limit: int = 300, root: Optional[Path] = None) -> str:
    """Return a short single-line message with no absolute host paths."""
    text = str(value)
    text = _CONTROL_RE.sub(" ", text)
    text = re.sub(r"\s+", " ", text).strip()
    for known in (str(root) if root is not None else "", os.path.expanduser("~")):
        if known and known not in ("/", "~"):
            text = text.replace(known, "<path>")
    text = _ABSOLUTE_PATH_RE.sub("<path>", text)
    if len(text) > limit:
        text = text[: limit - 1] + "…"
    return text


def _is_within(path: Path, root: Path) -> bool:
    try:
        path.relative_to(root)
        return True
    except ValueError:
        return False


# ---------------------------------------------------------------------------
# Audit log (tool name / time / result code only)


class AuditLog:
    """Append-only JSONL audit log with 0600 permissions.

    Records contain only the tool name, timestamp and result code.  Selection,
    context, vault text, arguments and paths are never passed here.
    """

    def __init__(self, path: Optional[str]):
        self._lock = threading.Lock()
        self.path: Optional[Path] = None
        if not path:
            return
        candidate = Path(path)
        if candidate.is_symlink():
            raise ConfigError("audit_log_unavailable", "audit log file must not be a symlink")
        flags = os.O_WRONLY | os.O_APPEND | os.O_CREAT | getattr(os, "O_NOFOLLOW", 0)
        try:
            fd = os.open(candidate, flags, 0o600)
            try:
                os.fchmod(fd, 0o600)
            finally:
                os.close(fd)
        except OSError as exc:
            raise ConfigError("audit_log_unavailable", "audit log file cannot be opened") from exc
        self.path = candidate

    def record(self, tool: str, result_code: str) -> None:
        if self.path is None:
            return
        entry = {"time": _utc_now(), "tool": tool, "result": result_code}
        data = (json.dumps(entry, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8")
        with self._lock:
            try:
                flags = os.O_WRONLY | os.O_APPEND | os.O_CREAT | getattr(os, "O_NOFOLLOW", 0)
                fd = os.open(self.path, flags, 0o600)
                try:
                    os.fchmod(fd, 0o600)
                    view = memoryview(data)
                    while view:
                        written = os.write(fd, view)
                        if written <= 0:
                            break
                        view = view[written:]
                finally:
                    os.close(fd)
            except OSError:
                # Audit failure must not leak content or break the tool response.
                pass


# ---------------------------------------------------------------------------
# Selection / context capture


def _empty_context() -> dict:
    return {
        "app": "",
        "bundleId": "",
        "windowTitle": "",
        "selection": "",
        "recentInput": "",
        "secure": False,
    }


class ContextProvider:
    """Best-effort context provider with a deterministic JSON file override.

    ``YABOMISH_MCP_CONTEXT_FILE`` (or an explicit ``context_file``) points at a
    JSON object with fields ``app``, ``bundleId``, ``windowTitle``, ``selection``,
    optional ``recentInput`` and ``secure``.  On macOS, live capture uses
    ``osascript`` and checks ``ioreg`` for secure keyboard entry first.  Live
    snapshots are cached for a short TTL; file snapshots are read fresh.
    """

    def __init__(
        self,
        context_file: Optional[str] = None,
        *,
        live: bool = True,
        clock: Callable[[], float] = time.monotonic,
    ):
        if context_file is None:
            context_file = os.environ.get("YABOMISH_MCP_CONTEXT_FILE") or None
        self.context_file = context_file or None
        self.live = live
        self._clock = clock
        self._lock = threading.Lock()
        self._cache: Optional[dict] = None
        self._cache_at = 0.0

    def snapshot(self) -> dict:
        if self.context_file is not None:
            return self._read_context_file()
        if not self.live:
            return _empty_context()
        now = self._clock()
        with self._lock:
            if self._cache is not None and now - self._cache_at < LIVE_CONTEXT_TTL:
                return dict(self._cache)
        context = self._read_live()
        with self._lock:
            self._cache = dict(context)
            self._cache_at = self._clock()
        return context

    @staticmethod
    def _get_text(data: dict, key: str, limit: int) -> str:
        value = data.get(key)
        if not isinstance(value, str):
            return ""
        value = value.replace("\x00", "")
        return _cap_text(value, limit)

    def _read_context_file(self) -> dict:
        context = _empty_context()
        try:
            with open(self.context_file, "rb") as handle:
                raw = handle.read(MAX_CONTEXT_FILE_BYTES + 1)
        except OSError:
            return context
        if len(raw) > MAX_CONTEXT_FILE_BYTES:
            return context
        try:
            data = json.loads(raw.decode("utf-8"))
        except (UnicodeDecodeError, ValueError, RecursionError):
            return context
        if not isinstance(data, dict):
            return context
        secure = data.get("secure") is True
        if not secure:
            context["app"] = self._get_text(data, "app", MAX_APP_CHARS)
            context["bundleId"] = self._get_text(data, "bundleId", MAX_BUNDLE_ID_CHARS)
            context["windowTitle"] = self._get_text(data, "windowTitle", MAX_WINDOW_TITLE_CHARS)
            context["selection"] = self._get_text(data, "selection", MAX_SELECTION_CHARS)
            context["recentInput"] = self._get_text(data, "recentInput", MAX_RECENT_INPUT_CHARS)
        context["secure"] = secure
        return context

    @staticmethod
    def _detect_secure_input() -> bool:
        # Fail closed: if the check cannot run, suppress selection entirely.
        try:
            proc = subprocess.run(
                ["ioreg", "-l", "-w", "0"],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                timeout=1,
                check=False,
                text=True,
                encoding="utf-8",
                errors="replace",
            )
        except (OSError, subprocess.SubprocessError):
            return True
        if proc.returncode != 0:
            return True
        output = proc.stdout or ""
        for match in re.finditer(r'"kCGSSessionSecureInputPID"\s*=\s*(\d+)', output):
            if int(match.group(1)) > 0:
                return True
        return False

    @staticmethod
    def _read_live() -> dict:
        context = _empty_context()
        if sys.platform != "darwin":
            return context
        if ContextProvider._detect_secure_input():
            context["secure"] = True
            return context
        script = (
            'set sep to ASCII character 30\n'
            'set appName to ""\n'
            'set bundleId to ""\n'
            'set winTitle to ""\n'
            'set selText to ""\n'
            'tell application "System Events"\n'
            '  try\n'
            '    set frontApp to first application process whose frontmost is true\n'
            '    set appName to name of frontApp\n'
            '    try\n'
            '      set bundleId to bundle identifier of frontApp\n'
            '    end try\n'
            '    try\n'
            '      set winTitle to name of front window of frontApp\n'
            '    end try\n'
            '    try\n'
            '      set focusedUi to focused UI element of frontApp\n'
            '      set selText to value of attribute "AXSelectedText" of focusedUi\n'
            '    end try\n'
            '  end try\n'
            'end tell\n'
            'return appName & sep & bundleId & sep & winTitle & sep & selText'
        )
        try:
            proc = subprocess.run(
                ["osascript", "-e", script],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                timeout=2,
                check=False,
                text=True,
                encoding="utf-8",
                errors="replace",
            )
        except (OSError, subprocess.SubprocessError):
            return context
        if proc.returncode != 0:
            return context
        raw = (proc.stdout or "").rstrip("\n")
        parts = raw.split("\x1e", 3)
        if len(parts) != 4:
            return context
        context["app"] = _cap_text(parts[0].replace("\x00", ""), MAX_APP_CHARS)
        context["bundleId"] = _cap_text(parts[1].replace("\x00", ""), MAX_BUNDLE_ID_CHARS)
        context["windowTitle"] = _cap_text(parts[2].replace("\x00", ""), MAX_WINDOW_TITLE_CHARS)
        context["selection"] = _cap_text(parts[3].replace("\x00", ""), MAX_SELECTION_CHARS)
        # Live recent input is unavailable by design (no keylogging).
        context["recentInput"] = ""
        return context


# ---------------------------------------------------------------------------
# Vault helpers


def _relative_parts(raw: Any, *, field: str = "path") -> list:
    if not isinstance(raw, str) or not raw:
        raise ToolError("invalid_arguments", f"{field} must be a non-empty string")
    if "\x00" in raw or "\\" in raw:
        raise ToolError("invalid_path", f"{field} contains invalid characters")
    if raw.startswith("/") or os.path.isabs(raw):
        raise ToolError("invalid_path", f"{field} must be relative")
    if _CONTROL_RE.search(raw):
        raise ToolError("invalid_path", f"{field} contains control characters")
    parts = raw.split("/")
    if any(part in ("", ".", "..") for part in parts):
        raise ToolError("invalid_path", f"{field} contains traversal or empty components")
    if any(part.startswith(".") for part in parts):
        raise ToolError("invalid_path", f"{field} must not contain hidden components")
    return parts


def _reject_symlink_components(root: Path, parts: list) -> None:
    current = root
    for part in parts:
        current = current / part
        if os.path.islink(current):
            raise ToolError("invalid_path", "path must not contain symlinks")


def _resolve_under(root: Path, parts: list) -> Path:
    candidate = root.joinpath(*parts)
    resolved = Path(os.path.realpath(candidate))
    if not _is_within(resolved, root) or resolved == root:
        raise ToolError("invalid_path", "path escapes the vault root")
    return candidate


def _validate_image_name(name: str) -> None:
    if not isinstance(name, str) or not name or len(name) > MAX_FILENAME_CHARS:
        raise ToolError("invalid_path", "invalid output filename")
    if name in (".", "..") or name.startswith("."):
        raise ToolError("invalid_path", "output filename must not be hidden")
    if _CONTROL_RE.search(name) or any(ch in _BAD_FILENAME_CHARS for ch in name):
        raise ToolError("invalid_path", "output filename contains invalid characters")
    if name.rstrip() != name or name.endswith("."):
        raise ToolError("invalid_path", "output filename has invalid whitespace or suffix")
    if not (name.endswith(".png") or name.endswith(".svg")):
        raise ToolError("invalid_path", "output must end in .png or .svg")


def _validate_inbox_name(raw: Any) -> str:
    if not isinstance(raw, str):
        raise ToolError("invalid_arguments", "filename must be a string")
    parts = _relative_parts(raw, field="filename")
    if len(parts) == 1:
        parts = ["00-inbox", parts[0]]
    if len(parts) != 2 or parts[0] != "00-inbox":
        raise ToolError("invalid_path", "filename must be a direct child of 00-inbox/")
    name = parts[1]
    if len(name) > MAX_FILENAME_CHARS:
        raise ToolError("invalid_path", "filename is too long")
    if name in (".", "..") or name.startswith("."):
        raise ToolError("invalid_path", "filename must not be hidden")
    if _CONTROL_RE.search(name) or any(ch in _BAD_FILENAME_CHARS for ch in name):
        raise ToolError("invalid_path", "filename contains invalid characters")
    if name.rstrip() != name or name.endswith("."):
        raise ToolError("invalid_path", "filename has invalid whitespace or suffix")
    if not name.endswith(".md") or len(name) <= 3:
        raise ToolError("invalid_path", "filename must end in .md")
    return name


def _yaml_quote(value: str) -> str:
    # A JSON string is a valid YAML double-quoted scalar; this avoids PyYAML.
    return json.dumps(value, ensure_ascii=False)


def _build_frontmatter(title: Optional[str]) -> str:
    lines = ["---", "status: draft"]
    if title:
        lines.append(f"title: {_yaml_quote(title)}")
    lines.append(f"created: {_yaml_quote(_utc_now())}")
    lines.append("source: yabomish-mcp")
    lines.append("---")
    return "\n".join(lines) + "\n\n"


def _note_title(text: str, stem: str) -> str:
    lines = text.splitlines()
    if lines and lines[0].strip() == "---":
        for line in lines[1:40]:
            stripped = line.strip()
            if stripped == "---":
                break
            if stripped.lower().startswith("title:"):
                value = stripped.split(":", 1)[1].strip()
                if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
                    value = value[1:-1]
                if value:
                    return _cap_text(value, CHART_TEXT_MAX)
    for line in lines[:20]:
        stripped = line.strip()
        if stripped.startswith("# "):
            heading = stripped[2:].strip()
            if heading:
                return _cap_text(heading, CHART_TEXT_MAX)
    return _cap_text(stem, CHART_TEXT_MAX)


def _snippet(text: str, query_folded: str) -> str:
    compact = re.sub(r"\s+", " ", text).strip()
    if not compact:
        return ""
    lowered = compact.casefold()
    index = lowered.find(query_folded)
    if index < 0:
        return _cap_text(compact, MAX_SNIPPET_CHARS)
    # casefold can change string length; recompute a safe raw offset.
    if len(lowered) != len(compact):
        index = compact.lower().find(query_folded.lower())
        if index < 0:
            index = 0
    start = max(0, index - 60)
    end = min(len(compact), index + len(query_folded) + 100)
    snippet = compact[start:end]
    if start > 0:
        snippet = "…" + snippet
    if end < len(compact):
        snippet = snippet + "…"
    return _cap_text(snippet, MAX_SNIPPET_CHARS)


# ---------------------------------------------------------------------------
# MCP tool definitions


TOOLS = [
    {
        "name": "get_selection",
        "description": "Read the current text selection and frontmost app on this Mac (empty if secure input or unavailable).",
        "inputSchema": {
            "type": "object",
            "properties": {},
            "required": [],
            "additionalProperties": False,
        },
    },
    {
        "name": "get_context",
        "description": "Read a bounded summary of the current app context and selection (empty if secure input or unavailable).",
        "inputSchema": {
            "type": "object",
            "properties": {},
            "required": [],
            "additionalProperties": False,
        },
    },
    {
        "name": "search_vault",
        "description": "Search Markdown notes in the configured vault by title and full text (case-insensitive).",
        "inputSchema": {
            "type": "object",
            "properties": {
                "query": {
                    "type": "string",
                    "minLength": 1,
                    "maxLength": MAX_QUERY_CHARS,
                    "description": "Search text (case-insensitive).",
                },
                "max_results": {
                    "type": "integer",
                    "minimum": 1,
                    "maximum": MAX_SEARCH_RESULTS,
                    "default": DEFAULT_SEARCH_RESULTS,
                },
            },
            "required": ["query"],
            "additionalProperties": False,
        },
    },
    {
        "name": "append_inbox",
        "description": "Create a new draft note under 00-inbox/*.md with status: draft frontmatter. Never overwrites.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "content": {
                    "type": "string",
                    "minLength": 1,
                    "maxLength": MAX_INBOX_CONTENT_BYTES,
                    "description": "Markdown body for the draft.",
                },
                "filename": {
                    "type": "string",
                    "maxLength": MAX_FILENAME_CHARS,
                    "description": "Optional name.md or 00-inbox/name.md.",
                },
                "title": {
                    "type": "string",
                    "maxLength": MAX_INBOX_TITLE_CHARS,
                    "description": "Optional note title written to frontmatter.",
                },
            },
            "required": ["content"],
            "additionalProperties": False,
        },
    },
    {
        "name": "create_chart",
        "description": "Render an allowlisted chart with Docker into attachments/*.png|svg and return its ![[embed]] markdown.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "type": {"type": "string", "enum": list(CHART_TYPES), "default": "bar"},
                "data": {
                    "type": "object",
                    "description": "Chart data JSON object (mutually exclusive with input).",
                },
                "input": {
                    "type": "string",
                    "description": "Relative path to a .csv file inside the vault (mutually exclusive with data).",
                },
                "output": {
                    "type": "string",
                    "description": "Optional relative output path under attachments/ ending in .png or .svg.",
                },
                "title": {"type": "string", "maxLength": CHART_TEXT_MAX},
                "x_label": {"type": "string", "maxLength": CHART_TEXT_MAX},
                "y_label": {"type": "string", "maxLength": CHART_TEXT_MAX},
                "width": {"type": "number", "minimum": 2, "maximum": 30},
                "height": {"type": "number", "minimum": 1, "maximum": 30},
                "dpi": {"type": "integer", "minimum": 72, "maximum": 600},
                "theme": {"type": "string", "enum": list(CHART_THEMES), "default": "light"},
            },
            "required": [],
            "additionalProperties": False,
        },
    },
]


def _validate_args(arguments: Any, allowed: tuple, required: tuple = ()) -> dict:
    if not isinstance(arguments, dict):
        raise ToolError("invalid_arguments", "arguments must be an object")
    for key in arguments:
        if key not in allowed:
            raise ToolError("invalid_arguments", "unknown argument")
    for key in required:
        if key not in arguments:
            raise ToolError("invalid_arguments", f"missing required argument: {key}")
    return arguments


def _chart_text(arguments: dict, key: str) -> Optional[str]:
    if key not in arguments:
        return None
    value = arguments[key]
    if not isinstance(value, str):
        raise ToolError("invalid_arguments", f"{key} must be a string")
    if len(value) > CHART_TEXT_MAX:
        raise ToolError("invalid_arguments", f"{key} exceeds {CHART_TEXT_MAX} characters")
    for char in value:
        if ord(char) < 32 and char not in "\n\t":
            raise ToolError("invalid_arguments", f"{key} contains control characters")
    return value


def _tool_result(payload: dict, is_error: bool) -> dict:
    text = json.dumps(payload, ensure_ascii=False, separators=(",", ":"))
    return {
        "content": [{"type": "text", "text": text}],
        "structuredContent": payload,
        "isError": bool(is_error),
    }


def _rpc_error(request_id: Any, code: int, message: str, data: Optional[dict] = None) -> dict:
    error = {"code": code, "message": message}
    if data is not None:
        error["data"] = data
    return {"jsonrpc": "2.0", "id": request_id, "error": error}


# ---------------------------------------------------------------------------
# Application / tool dispatch


class App:
    def __init__(
        self,
        *,
        vault: Optional[str] = None,
        token: Optional[str] = None,
        audit_log: Optional[str] = None,
        context_file: Optional[str] = None,
        live_capture: bool = True,
        docker_binary: str = "docker",
        docker_image: str = CHART_IMAGE,
        runner: Optional[Callable[..., Any]] = None,
    ):
        self.root: Optional[Path] = None
        if vault is not None:
            if not isinstance(vault, str) or not vault:
                raise ConfigError("invalid_vault", "vault path is empty")
            candidate = Path(os.path.realpath(vault))
            if not candidate.is_dir():
                raise ConfigError("invalid_vault", "vault directory does not exist")
            self.root = candidate
        self.token = token if token else None
        self.audit = AuditLog(audit_log)
        self.context = ContextProvider(context_file, live=live_capture)
        self.docker_binary = docker_binary
        self.docker_image = docker_image
        self.runner = runner or subprocess.run

    # -- protocol -----------------------------------------------------------

    def handle_message(self, item: Any) -> Optional[dict]:
        if not isinstance(item, dict):
            return _rpc_error(None, -32600, "Invalid Request")
        has_id = "id" in item
        method = item.get("method")
        if item.get("jsonrpc") != "2.0":
            return _rpc_error(item.get("id"), -32600, "Invalid Request")
        if not isinstance(method, str) or not method:
            return _rpc_error(item.get("id"), -32600, "Invalid Request")
        if not has_id:
            # A valid JSON-RPC notification (e.g. notifications/initialized) never gets a reply.
            return None
        # Requests with an id always get a response; notifications/* with an id is method-not-found.
        request_id = item.get("id")
        params = item.get("params", {})
        try:
            result = self._dispatch(method, params)
        except JsonRpcError as exc:
            return _rpc_error(request_id, exc.code, exc.message, exc.data)
        except Exception:
            return _rpc_error(request_id, -32603, "Internal error")
        return {"jsonrpc": "2.0", "id": request_id, "result": result}

    def _dispatch(self, method: str, params: Any) -> dict:
        if method == "initialize":
            if params is None:
                params = {}
            if not isinstance(params, dict):
                raise JsonRpcError(-32602, "Invalid params", {"code": "invalid_params"})
            requested = params.get("protocolVersion")
            version = (
                requested
                if isinstance(requested, str) and requested in SUPPORTED_PROTOCOL_VERSIONS
                else LATEST_PROTOCOL_VERSION
            )
            return {
                "protocolVersion": version,
                "capabilities": {"tools": {"listChanged": False}},
                "serverInfo": {"name": SERVICE_NAME, "version": SERVICE_VERSION},
            }
        if method == "ping":
            if params is not None and not isinstance(params, dict):
                raise JsonRpcError(-32602, "Invalid params", {"code": "invalid_params"})
            return {}
        if method == "tools/list":
            if params is not None and not isinstance(params, dict):
                raise JsonRpcError(-32602, "Invalid params", {"code": "invalid_params"})
            return {"tools": TOOLS}
        if method == "tools/call":
            if params is None:
                params = {}
            if not isinstance(params, dict):
                raise JsonRpcError(-32602, "Invalid params", {"code": "invalid_params"})
            name = params.get("name")
            if not isinstance(name, str) or not name:
                raise JsonRpcError(-32602, "Invalid params", {"code": "invalid_params"})
            arguments = params.get("arguments", {})
            if arguments is None:
                arguments = {}
            if not isinstance(arguments, dict):
                raise JsonRpcError(-32602, "Invalid params", {"code": "invalid_params"})
            if name not in TOOL_NAMES:
                self.audit.record("unknown", "unknown_tool")
                raise JsonRpcError(-32602, "Unknown tool", {"code": "unknown_tool"})
            payload, is_error = self.call_tool(name, arguments)
            return _tool_result(payload, is_error)
        raise JsonRpcError(-32601, "Method not found", {"code": "method_not_found"})

    def call_tool(self, name: str, arguments: dict) -> tuple:
        try:
            if name == "get_selection":
                payload = self._tool_get_selection(arguments)
            elif name == "get_context":
                payload = self._tool_get_context(arguments)
            elif name == "search_vault":
                payload = self._tool_search_vault(arguments)
            elif name == "append_inbox":
                payload = self._tool_append_inbox(arguments)
            elif name == "create_chart":
                payload = self._tool_create_chart(arguments)
            else:
                raise ToolError("unknown_tool", "unknown tool")
        except ToolError as exc:
            code = exc.code if _SAFE_CODE_RE.match(exc.code) else "tool_error"
            message = sanitize_text(exc.message, 300, self.root)
            self.audit.record(name, code)
            return {"ok": False, "error": {"code": code, "message": message}}, True
        except Exception:
            self.audit.record(name, "internal_error")
            return {"ok": False, "error": {"code": "internal_error", "message": "Internal error"}}, True
        self.audit.record(name, "ok")
        return payload, False

    # -- context tools ------------------------------------------------------

    def _tool_get_selection(self, arguments: dict) -> dict:
        _validate_args(arguments, ())
        context = self.context.snapshot()
        return {
            "selection": context["selection"],
            "app": context["app"],
            "bundleId": context["bundleId"],
        }

    def _tool_get_context(self, arguments: dict) -> dict:
        _validate_args(arguments, ())
        context = self.context.snapshot()
        summary = " ".join(context["selection"].split())
        return {
            "app": context["app"],
            "bundleId": context["bundleId"],
            "windowTitle": context["windowTitle"],
            "selectionSummary": _cap_text(summary, MAX_SUMMARY_CHARS),
            "recentInput": context["recentInput"],
        }

    # -- vault tools --------------------------------------------------------

    def _require_root(self) -> Path:
        if self.root is None:
            raise ToolError("vault_unavailable", "vault is not configured")
        return self.root

    def _tool_search_vault(self, arguments: dict) -> dict:
        _validate_args(arguments, ("query", "max_results"), ("query",))
        query = arguments.get("query")
        if not isinstance(query, str):
            raise ToolError("invalid_arguments", "query must be a string")
        query = query.strip()
        if not query:
            raise ToolError("invalid_arguments", "query must not be empty")
        if len(query) > MAX_QUERY_CHARS:
            raise ToolError("invalid_arguments", f"query exceeds {MAX_QUERY_CHARS} characters")
        max_results = arguments.get("max_results", DEFAULT_SEARCH_RESULTS)
        if isinstance(max_results, bool) or not isinstance(max_results, int):
            raise ToolError("invalid_arguments", "max_results must be an integer")
        if not 1 <= max_results <= MAX_SEARCH_RESULTS:
            raise ToolError(
                "invalid_arguments", f"max_results must be between 1 and {MAX_SEARCH_RESULTS}"
            )
        root = self._require_root()
        folded = query.casefold()
        matches = []
        scanned = 0
        stop = False
        for dirpath, dirnames, filenames in os.walk(root, topdown=True, followlinks=False):
            dirnames[:] = sorted(
                name
                for name in dirnames
                if not name.startswith(".")
                and not os.path.islink(os.path.join(dirpath, name))
            )
            for filename in sorted(filenames):
                if stop:
                    break
                if filename.startswith(".") or not filename.endswith(".md"):
                    continue
                full = os.path.join(dirpath, filename)
                if os.path.islink(full) or not os.path.isfile(full):
                    continue
                try:
                    if not _is_within(Path(os.path.realpath(full)), root):
                        continue
                    if os.path.getsize(full) > MAX_SEARCH_FILE_BYTES:
                        continue
                    with open(full, "rb") as handle:
                        raw = handle.read(MAX_SEARCH_FILE_BYTES + 1)
                except OSError:
                    continue
                if len(raw) > MAX_SEARCH_FILE_BYTES:
                    continue
                scanned += 1
                if scanned > MAX_SEARCH_FILES:
                    stop = True
                    break
                text = raw.decode("utf-8", errors="replace")
                stem = filename[:-3]
                title = _note_title(text, stem)
                title_hit = folded in title.casefold() or folded in stem.casefold()
                content_hit = folded in text.casefold()
                if not title_hit and not content_hit:
                    continue
                relative = os.path.relpath(full, root).replace(os.sep, "/")
                snippet = _snippet(text, folded)
                matches.append((0 if title_hit else 1, relative.casefold(), relative, title, snippet))
        matches.sort(key=lambda entry: (entry[0], entry[1], entry[2]))
        results = [
            {"path": entry[2], "title": entry[3], "snippet": entry[4]}
            for entry in matches[:max_results]
        ]
        return {"query": query, "count": len(results), "results": results}

    def _tool_append_inbox(self, arguments: dict) -> dict:
        _validate_args(arguments, ("content", "filename", "title"), ("content",))
        content = arguments.get("content")
        if not isinstance(content, str) or not content.strip():
            raise ToolError("invalid_arguments", "content must be a non-empty string")
        title: Optional[str] = None
        if "title" in arguments:
            raw_title = arguments["title"]
            if not isinstance(raw_title, str):
                raise ToolError("invalid_arguments", "title must be a string")
            stripped_title = raw_title.strip()
            if len(stripped_title) > MAX_INBOX_TITLE_CHARS:
                raise ToolError(
                    "invalid_arguments", f"title exceeds {MAX_INBOX_TITLE_CHARS} characters"
                )
            if _CONTROL_OR_NEWLINE_RE.search(stripped_title):
                raise ToolError("invalid_arguments", "title must be a single line")
            title = stripped_title or None
        root = self._require_root()
        if "filename" in arguments:
            name = _validate_inbox_name(arguments["filename"])
        else:
            slug = re.sub(r"[^\w\- ]+", "", title or "", flags=re.UNICODE)
            slug = re.sub(r"\s+", "-", slug).strip("-_")[:60]
            name = f"{slug or 'draft'}-{_utc_stamp()}-{secrets.token_hex(3)}.md"
            if len(name) > MAX_FILENAME_CHARS:
                name = name[: -len(".md") - 8] + "-" + secrets.token_hex(3) + ".md"
        try:
            body_bytes = content.encode("utf-8")
        except UnicodeEncodeError as exc:
            raise ToolError("invalid_arguments", "content is not valid UTF-8") from exc
        if len(body_bytes) > MAX_INBOX_CONTENT_BYTES:
            raise ToolError(
                "invalid_arguments", f"content exceeds {MAX_INBOX_CONTENT_BYTES} bytes"
            )
        document = _build_frontmatter(title) + content
        if not document.endswith("\n"):
            document += "\n"
        data = document.encode("utf-8")
        if len(data) > MAX_INBOX_CONTENT_BYTES + 4096:
            raise ToolError("invalid_arguments", "draft is too large")

        inbox = root / "00-inbox"
        if os.path.islink(inbox):
            raise ToolError("invalid_path", "00-inbox must not be a symlink")
        try:
            if inbox.exists():
                if not inbox.is_dir():
                    raise ToolError("invalid_path", "00-inbox is not a directory")
            else:
                try:
                    os.mkdir(inbox, 0o700)
                except FileExistsError:
                    if os.path.islink(inbox) or not inbox.is_dir():
                        raise ToolError("invalid_path", "00-inbox is not a directory")
        except ToolError:
            raise
        except OSError as exc:
            raise ToolError("write_failed", "cannot prepare 00-inbox") from exc
        inbox_real = Path(os.path.realpath(inbox))
        if not _is_within(inbox_real, root) or inbox_real == root or os.path.islink(inbox):
            raise ToolError("invalid_path", "00-inbox escapes the vault root")
        target = inbox / name
        if os.path.islink(target):
            raise ToolError("invalid_path", "note path must not be a symlink")
        if os.path.lexists(target):
            raise ToolError("already_exists", "a note with that filename already exists")
        if not _is_within(Path(os.path.realpath(target)), root):
            raise ToolError("invalid_path", "note path escapes the vault root")

        temp_path: Optional[str] = None
        try:
            fd, temp_path = tempfile.mkstemp(prefix=".yabomish-tmp-", suffix=".md", dir=str(inbox))
            wrote = 0
            try:
                os.fchmod(fd, 0o600)
                view = memoryview(data)
                while view:
                    written = os.write(fd, view)
                    if written <= 0:
                        raise OSError("short write")
                    wrote += written
                    view = view[written:]
                os.fsync(fd)
            finally:
                os.close(fd)
            if wrote != len(data):
                raise OSError("short write")
            try:
                os.link(temp_path, target)
            except FileExistsError as exc:
                raise ToolError("already_exists", "a note with that filename already exists") from exc
            except OSError as exc:
                # Filesystem without hardlinks: exclusive create is still no-overwrite.
                if exc.errno not in (errno.EPERM, errno.EOPNOTSUPP, errno.ENOSYS):
                    raise
                direct = None
                try:
                    try:
                        direct = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
                    except FileExistsError as exists_exc:
                        raise ToolError(
                            "already_exists", "a note with that filename already exists"
                        ) from exists_exc
                    view = memoryview(data)
                    while view:
                        written = os.write(direct, view)
                        if written <= 0:
                            raise OSError("short write")
                        view = view[written:]
                    os.fsync(direct)
                except OSError:
                    if direct is not None:
                        try:
                            os.close(direct)
                        except OSError:
                            pass
                        direct = None
                        try:
                            os.unlink(target)
                        except OSError:
                            pass
                    raise
                finally:
                    if direct is not None:
                        try:
                            os.close(direct)
                        except OSError:
                            pass
        except ToolError:
            raise
        except OSError as exc:
            raise ToolError("write_failed", "cannot write draft note") from exc
        finally:
            if temp_path is not None:
                try:
                    os.unlink(temp_path)
                except OSError:
                    pass
        return {"path": f"00-inbox/{name}", "status": "draft", "bytes": len(data)}

    # -- chart tool ---------------------------------------------------------

    def _validate_chart_output(self, root: Path, raw: Any) -> tuple:
        parts = _relative_parts(raw, field="output")
        if len(parts) == 1:
            parts = ["attachments", parts[0]]
        if len(parts) != 2 or parts[0] != "attachments":
            raise ToolError("invalid_path", "output must be a file directly under attachments/")
        name = parts[1]
        _validate_image_name(name)
        _reject_symlink_components(root, parts)
        candidate = _resolve_under(root, parts)
        if candidate.exists() and not candidate.is_file():
            raise ToolError("invalid_path", "output path is not a regular file")
        return "/".join(parts), name, candidate

    def _validate_chart_input(self, root: Path, raw: Any) -> tuple:
        parts = _relative_parts(raw, field="input")
        if not parts[-1].endswith(".csv") or len(parts[-1]) <= 4:
            raise ToolError("invalid_path", "input must end in .csv")
        _reject_symlink_components(root, parts)
        candidate = _resolve_under(root, parts)
        if not candidate.is_file():
            raise ToolError("not_found", "input CSV does not exist")
        try:
            size = candidate.stat().st_size
        except OSError as exc:
            raise ToolError("invalid_path", "input CSV cannot be read") from exc
        if size > CHART_CSV_MAX_BYTES:
            raise ToolError("invalid_arguments", "input CSV exceeds 1 MiB")
        return "/".join(parts), candidate

    def _docker_available(self) -> bool:
        try:
            proc = self.runner(
                [self.docker_binary, "info"],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=DOCKER_INFO_TIMEOUT,
                check=False,
            )
        except (OSError, subprocess.SubprocessError):
            return False
        return getattr(proc, "returncode", 1) == 0

    def _docker_image_available(self) -> bool:
        try:
            proc = self.runner(
                [self.docker_binary, "image", "inspect", self.docker_image],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=DOCKER_INFO_TIMEOUT,
                check=False,
            )
        except (OSError, subprocess.SubprocessError):
            return False
        return getattr(proc, "returncode", 1) == 0

    @staticmethod
    def _decode_process_output(value: Any) -> str:
        if value is None:
            return ""
        if isinstance(value, bytes):
            return value.decode("utf-8", errors="replace")
        return str(value)

    def _tool_create_chart(self, arguments: dict) -> dict:
        allowed = (
            "type",
            "data",
            "input",
            "output",
            "title",
            "x_label",
            "y_label",
            "width",
            "height",
            "dpi",
            "theme",
        )
        _validate_args(arguments, allowed)
        chart_type = arguments.get("type", "bar")
        if not isinstance(chart_type, str) or chart_type not in CHART_TYPES:
            raise ToolError("invalid_arguments", "type must be one of " + ", ".join(CHART_TYPES))
        has_data = "data" in arguments
        has_input = "input" in arguments
        if has_data == has_input:
            raise ToolError("invalid_arguments", "provide exactly one of data or input")
        root = self._require_root()

        data_bytes: Optional[bytes] = None
        csv_rel: Optional[str] = None
        if has_data:
            data = arguments["data"]
            if not isinstance(data, dict):
                raise ToolError("invalid_arguments", "data must be a JSON object")
            try:
                data_text = json.dumps(
                    data, ensure_ascii=False, allow_nan=False, separators=(",", ":")
                )
                data_bytes = data_text.encode("utf-8")
            except (ValueError, TypeError, RecursionError, UnicodeEncodeError) as exc:
                raise ToolError(
                    "invalid_arguments", "data must be JSON-serializable with finite numbers"
                ) from exc
            if len(data_bytes) > CHART_JSON_MAX_BYTES:
                raise ToolError("invalid_arguments", "data exceeds 1 MiB")
        else:
            if chart_type in ("scatter", "histogram"):
                raise ToolError(
                    "invalid_arguments", f"input CSV is not supported for {chart_type}"
                )
            csv_rel, _ = self._validate_chart_input(root, arguments["input"])

        if "output" in arguments:
            out_rel, out_name, out_path = self._validate_chart_output(root, arguments["output"])
        else:
            out_name = f"chart-{_utc_stamp()}-{secrets.token_hex(3)}.png"
            out_rel, out_name, out_path = self._validate_chart_output(
                root, f"attachments/{out_name}"
            )

        title = _chart_text(arguments, "title")
        x_label = _chart_text(arguments, "x_label")
        y_label = _chart_text(arguments, "y_label")
        width = arguments.get("width", 8.0)
        height = arguments.get("height", 4.5)
        dpi = arguments.get("dpi", 150)
        theme = arguments.get("theme", "light")
        if isinstance(width, bool) or not isinstance(width, (int, float)):
            raise ToolError("invalid_arguments", "width must be a number")
        if isinstance(height, bool) or not isinstance(height, (int, float)):
            raise ToolError("invalid_arguments", "height must be a number")
        try:
            width = float(width)
            height = float(height)
        except (OverflowError, ValueError, TypeError) as exc:
            raise ToolError("invalid_arguments", "width/height must be in range") from exc
        if not math.isfinite(width) or not 2.0 <= width <= 30.0:
            raise ToolError("invalid_arguments", "width must be between 2 and 30")
        if not math.isfinite(height) or not 1.0 <= height <= 30.0:
            raise ToolError("invalid_arguments", "height must be between 1 and 30")
        if isinstance(dpi, bool) or not isinstance(dpi, int):
            raise ToolError("invalid_arguments", "dpi must be an integer")
        if not 72 <= dpi <= 600:
            raise ToolError("invalid_arguments", "dpi must be between 72 and 600")
        if width * height * dpi * dpi > 16_000_000:
            raise ToolError("invalid_arguments", "width*height*dpi^2 must not exceed 16000000")
        if not isinstance(theme, str) or theme not in CHART_THEMES:
            raise ToolError("invalid_arguments", "theme must be light or dark")

        if not self._docker_available():
            raise ToolError(
                "docker_unavailable",
                "Docker is not available; install/start Docker or the yabomish/tools image and try again",
            )
        if not self._docker_image_available():
            raise ToolError(
                "docker_unavailable",
                "yabomish/tools image is not available locally; build the image and try again",
            )

        container_name = f"yabomish-tools-{secrets.token_hex(8)}"
        command = [
            self.docker_binary,
            "run",
            "--rm",
            "--pull=never",
            "--name",
            container_name,
            "--read-only",
            "--tmpfs",
            DOCKER_TMPFS,
            "--cap-drop",
            "ALL",
            "--security-opt",
            "no-new-privileges",
            "--network",
            "none",
            "--memory",
            DOCKER_MEMORY,
            "--cpus",
            DOCKER_CPUS,
            "--pids-limit",
            DOCKER_PIDS_LIMIT,
        ]
        if hasattr(os, "getuid"):
            command.extend(["--user", f"{os.getuid()}:{os.getgid()}"])
        if data_bytes is not None:
            # -i 是 docker run 的選項，必須放在 image 之前才會把 stdin 接進容器。
            command.append("-i")
        command.extend(
            [
                "-v",
                f"{root}:/vault:rw",
                self.docker_image,
                "python",
                "chart.py",
                "--type",
                chart_type,
                "--output",
                f"/vault/{out_rel}",
            ]
        )
        if data_bytes is not None:
            command.extend(["--data", "-"])
        else:
            command.extend(["--input", f"/vault/{csv_rel}"])
        if title is not None:
            command.extend(["--title", title])
        if x_label is not None:
            command.extend(["--x-label", x_label])
        if y_label is not None:
            command.extend(["--y-label", y_label])
        command.extend(["--width", str(width), "--height", str(height), "--dpi", str(dpi)])
        command.extend(["--theme", theme])

        try:
            proc = self.runner(
                command,
                input=data_bytes,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                timeout=CHART_TIMEOUT,
                check=False,
            )
        except subprocess.TimeoutExpired as exc:
            try:
                self.runner(
                    [self.docker_binary, "rm", "-f", container_name],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    timeout=5,
                    check=False,
                )
            except (OSError, subprocess.SubprocessError):
                pass
            raise ToolError("chart_timeout", "chart rendering timed out") from exc
        except FileNotFoundError as exc:
            raise ToolError("docker_unavailable", "Docker is not available") from exc
        except OSError as exc:
            raise ToolError("chart_failed", "chart command could not be executed") from exc

        stdout = self._decode_process_output(getattr(proc, "stdout", None))
        stderr = self._decode_process_output(getattr(proc, "stderr", None))
        if getattr(proc, "returncode", 1) != 0:
            code = "chart_failed"
            message = sanitize_text(stderr or "chart rendering failed", 300, root)
            for line in reversed(stderr.splitlines()):
                line = line.strip()
                if not line:
                    continue
                try:
                    parsed = json.loads(line)
                except ValueError:
                    continue
                if isinstance(parsed, dict) and isinstance(parsed.get("error"), dict):
                    raw_code = parsed["error"].get("code")
                    if isinstance(raw_code, str) and _SAFE_CODE_RE.match(raw_code):
                        code = raw_code
                    raw_message = parsed["error"].get("message")
                    if isinstance(raw_message, str) and raw_message:
                        message = sanitize_text(raw_message, 300, root)
                    break
            raise ToolError(code, message or "chart rendering failed")
        info = None
        for line in reversed(stdout.splitlines()):
            line = line.strip()
            if not line:
                continue
            try:
                info = json.loads(line)
                break
            except ValueError:
                info = None
        if not isinstance(info, dict) or info.get("ok") is not True:
            raise ToolError("chart_failed", "chart tool returned an invalid result")

        # Verify the rendered file on the host; never trust a path from output.
        attachments = root / "attachments"
        if os.path.islink(attachments) or not attachments.is_dir():
            raise ToolError("chart_failed", "attachments directory is unavailable")
        attachments_real = Path(os.path.realpath(attachments))
        if not _is_within(attachments_real, root):
            raise ToolError("invalid_path", "attachments directory escapes the vault root")
        if os.path.islink(out_path) or not out_path.is_file():
            raise ToolError("chart_failed", "chart output file was not created")
        try:
            resolved_out = Path(os.path.realpath(out_path))
            size = out_path.stat().st_size
        except OSError as exc:
            raise ToolError("chart_failed", "chart output file cannot be read") from exc
        if not _is_within(resolved_out, attachments_real):
            raise ToolError("invalid_path", "chart output escapes attachments/")
        if size <= 0:
            raise ToolError("chart_failed", "chart output file is empty")
        return {
            "path": out_rel,
            "markdown": f"![[{out_name}]]",
            "format": out_name.rsplit(".", 1)[-1],
            "type": chart_type,
            "bytes": size,
        }


# ---------------------------------------------------------------------------
# HTTP server


class YabomishHTTPServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(self, app: App, port: int):
        self.app = app
        super().__init__((HOST, port), MCPHandler)


class MCPHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "YabomishMCP/" + SERVICE_VERSION
    sys_version = ""

    def log_message(self, fmt: str, *args: Any) -> None:
        # Never log request bodies, selections or context.
        return

    @property
    def app(self) -> App:
        return self.server.app

    def _send_json(
        self,
        status: int,
        payload: Any,
        extra_headers: Optional[dict] = None,
        close: bool = False,
    ) -> None:
        body = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        for key, value in (extra_headers or {}).items():
            self.send_header(key, value)
        if close:
            self.send_header("Connection", "close")
            self.close_connection = True
        self.end_headers()
        if self.command != "HEAD":
            try:
                self.wfile.write(body)
            except OSError:
                pass

    def _send_empty(self, status: int = 202) -> None:
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", "0")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()

    def _http_error(
        self,
        status: int,
        code: str,
        message: str,
        extra_headers: Optional[dict] = None,
    ) -> None:
        self._send_json(
            status,
            {"ok": False, "error": {"code": code, "message": message}},
            extra_headers=extra_headers,
            close=True,
        )

    def _path(self) -> str:
        try:
            return urlsplit(self.path).path
        except ValueError:
            return ""

    def _local_request_allowed(self) -> bool:
        host = self.headers.get("Host", "").strip().lower()
        if host:
            hostname = host
            if hostname.startswith("["):
                end = hostname.find("]")
                if end == -1:
                    return False
                hostport = hostname[end + 1:]
                hostname = hostname[1:end]
                if hostport and (not hostport.startswith(":") or not hostport[1:].isdigit()):
                    return False
            elif ":" in hostname:
                hostname, port_text = hostname.rsplit(":", 1)
                if not port_text.isdigit():
                    return False
            if hostname not in ("127.0.0.1", "localhost", "::1"):
                return False
        origin = self.headers.get("Origin")
        if origin:
            try:
                parsed = urlsplit(origin)
            except ValueError:
                return False
            if parsed.scheme not in ("http", "https") or parsed.hostname not in ("127.0.0.1", "localhost", "::1"):
                return False
            if parsed.port is not None and parsed.port != self.server.server_address[1]:
                return False
        return True

    def _reject_foreign_request(self) -> bool:
        if self._local_request_allowed():
            return False
        self._http_error(403, "forbidden_origin", "Only localhost MCP requests are allowed")
        return True

    def do_GET(self) -> None:
        if self._reject_foreign_request():
            return
        path = self._path()
        if path == "/healthz":
            self._send_json(200, {"ok": True, "service": SERVICE_NAME, "status": "ok"})
            return
        if path == "/mcp":
            self._http_error(
                405,
                "method_not_allowed",
                "Use POST /mcp",
                extra_headers={"Allow": "POST"},
            )
            return
        self._http_error(404, "not_found", "Not found")

    def do_HEAD(self) -> None:
        if self._reject_foreign_request():
            return
        path = self._path()
        if path == "/healthz":
            self._send_json(200, {"ok": True, "service": SERVICE_NAME, "status": "ok"})
            return
        self._http_error(404, "not_found", "Not found")

    def _authorized(self) -> bool:
        token = self.app.token
        if token is None:
            return True
        header = self.headers.get("Authorization", "")
        scheme, separator, credentials = header.partition(" ")
        if not separator or scheme.lower() != "bearer":
            return False
        presented = credentials.strip()
        if not presented:
            return False
        return hmac.compare_digest(presented.encode("utf-8"), token.encode("utf-8"))

    def do_POST(self) -> None:
        if self._reject_foreign_request():
            return
        if self._path() != "/mcp":
            self._http_error(404, "not_found", "Not found")
            return
        if not self._authorized():
            self._http_error(
                401,
                "unauthorized",
                "Bearer token required",
                extra_headers={"WWW-Authenticate": "Bearer"},
            )
            return
        content_type = self.headers.get("Content-Type", "")
        media_type = content_type.split(";", 1)[0].strip().lower()
        if media_type != "application/json":
            self._http_error(415, "unsupported_media_type", "Content-Type must be application/json")
            return
        length_header = self.headers.get("Content-Length")
        if length_header is None:
            self._http_error(411, "length_required", "Content-Length header is required")
            return
        try:
            length = int(length_header)
        except ValueError:
            self._http_error(400, "invalid_request", "Invalid Content-Length")
            return
        if length < 0:
            self._http_error(400, "invalid_request", "Invalid Content-Length")
            return
        if length > MAX_REQUEST_BYTES:
            self._http_error(413, "request_too_large", "Request body is too large")
            return
        try:
            body = self.rfile.read(length)
        except OSError:
            self._http_error(400, "invalid_request", "Cannot read request body")
            return
        if len(body) != length:
            self._http_error(400, "invalid_request", "Incomplete request body")
            return

        def reject_constant(_token: str) -> None:
            raise ValueError("non-finite JSON number")

        try:
            parsed = json.loads(
                body.decode("utf-8"),
                parse_constant=reject_constant,
            )
        except (UnicodeDecodeError, ValueError, RecursionError):
            self._send_json(400, _rpc_error(None, -32700, "Parse error"), close=True)
            return

        if isinstance(parsed, list):
            if not parsed:
                self._send_json(400, _rpc_error(None, -32600, "Invalid Request"), close=True)
                return
            responses = []
            for item in parsed:
                response = self.app.handle_message(item)
                if response is not None:
                    responses.append(response)
            if not responses:
                self._send_empty(202)
            else:
                self._send_json(200, responses)
            return
        if not isinstance(parsed, dict):
            self._send_json(400, _rpc_error(None, -32600, "Invalid Request"), close=True)
            return
        response = self.app.handle_message(parsed)
        if response is None:
            self._send_empty(202)
            return
        self._send_json(200, response)

    def _method_not_allowed(self) -> None:
        self._http_error(
            405,
            "method_not_allowed",
            "Method not allowed",
            extra_headers={"Allow": "GET, POST, HEAD"},
        )

    do_PUT = _method_not_allowed
    do_DELETE = _method_not_allowed
    do_PATCH = _method_not_allowed
    do_OPTIONS = _method_not_allowed


# ---------------------------------------------------------------------------
# CLI


def _watch_parent(parent_pid: int) -> None:
    """Exit when the launching app/process disappears (prevents orphan sidecars)."""
    while True:
        time.sleep(0.5)
        try:
            if os.getppid() != parent_pid:
                os._exit(0)
            os.kill(parent_pid, 0)
        except ProcessLookupError:
            os._exit(0)
        except PermissionError:
            continue


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="yabomish_mcp.py",
        description="Yabomish local MCP helper (127.0.0.1 only, stdlib only).",
    )
    parser.add_argument(
        "--port",
        type=int,
        default=DEFAULT_PORT,
        help=f"TCP port on {HOST} (default: {DEFAULT_PORT}; 0 picks an ephemeral port)",
    )
    parser.add_argument(
        "--vault",
        default=None,
        help="Single vault root directory for search_vault/append_inbox/create_chart",
    )
    parser.add_argument(
        "--token",
        default=None,
        help="Optional bearer token required on /mcp (for tunnel exposure); prefer --token-file or YABOMISH_MCP_TOKEN",
    )
    parser.add_argument(
        "--token-file",
        default=None,
        help="Read the /mcp bearer token from this file (for tunnel exposure)",
    )
    parser.add_argument(
        "--audit-log",
        default=None,
        help="Optional JSONL audit log path (created 0600; tool/time/result only)",
    )
    parser.add_argument(
        "--parent-pid",
        type=int,
        default=None,
        help="Exit automatically when this parent PID disappears (used by app sidecar)",
    )
    return parser


def main(argv: Optional[list] = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    if not 0 <= args.port <= 65535:
        parser.error("--port must be between 0 and 65535")
    if args.parent_pid is not None and args.parent_pid <= 1:
        parser.error("--parent-pid must be > 1")
    if args.token and args.token_file:
        parser.error("use only one of --token or --token-file")
    token = args.token or os.environ.get("YABOMISH_MCP_TOKEN")
    if args.token_file:
        try:
            with open(args.token_file, "r", encoding="utf-8") as handle:
                token = handle.read().strip()
        except OSError:
            print(
                json.dumps(
                    {"ok": False, "error": {"code": "invalid_token_file", "message": "cannot read token file"}},
                    ensure_ascii=False,
                ),
                file=sys.stderr,
                flush=True,
            )
            return 2
        if not token:
            print(
                json.dumps(
                    {"ok": False, "error": {"code": "invalid_token_file", "message": "token file is empty"}},
                    ensure_ascii=False,
                ),
                file=sys.stderr,
                flush=True,
            )
            return 2
    try:
        app = App(vault=args.vault, token=token, audit_log=args.audit_log)
    except ConfigError as exc:
        print(
            json.dumps(
                {"ok": False, "error": {"code": exc.code, "message": exc.message}},
                ensure_ascii=False,
            ),
            file=sys.stderr,
            flush=True,
        )
        return 2
    try:
        server = YabomishHTTPServer(app, args.port)
    except OSError:
        print(
            json.dumps(
                {
                    "ok": False,
                    "error": {"code": "bind_failed", "message": "cannot bind local MCP port"},
                }
            ),
            file=sys.stderr,
            flush=True,
        )
        return 1
    if args.parent_pid is not None:
        threading.Thread(target=_watch_parent, args=(args.parent_pid,), daemon=True).start()
    print(
        json.dumps({"ok": True, "host": HOST, "port": server.server_address[1]}),
        flush=True,
    )
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
