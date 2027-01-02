#!/usr/bin/env python3
"""Static and CLI tests for docker/tools (issue #109).

No Docker daemon or matplotlib is required: the Dockerfile/README are checked
statically and chart.py is exercised only through --help and validation
failures (matplotlib is imported lazily after validation).
"""

from __future__ import annotations

import ast
import importlib.util
import json
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOLS_DIR = ROOT / "docker/tools"
DOCKERFILE = TOOLS_DIR / "Dockerfile"
CHART = TOOLS_DIR / "chart.py"
REQUIREMENTS = TOOLS_DIR / "requirements.txt"
MERMAID_CONFIG = TOOLS_DIR / "mermaid-puppeteer.json"
README = TOOLS_DIR / "README.md"


def load_chart_module():
    spec = importlib.util.spec_from_file_location("yabomish_docker_chart", CHART)
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


class DockerfileInvariantsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.text = DOCKERFILE.read_text(encoding="utf-8")
        cls.lines = cls.text.splitlines()

    def test_base_image_is_tagged_and_digest_if_present_is_wellformed(self):
        froms = re.findall(r"^\s*FROM\s+(.+)$", self.text, re.M)
        self.assertEqual(len(froms), 1, "expected a single build stage")
        self.assertEqual(froms[0].strip(), "${BASE_IMAGE}")
        match = re.search(r"^\s*ARG\s+BASE_IMAGE=(\S+)\s*$", self.text, re.M)
        self.assertIsNotNone(match, "BASE_IMAGE default must be documented")
        base = match.group(1)
        self.assertIn(":", base)
        self.assertFalse(base.endswith(":latest"), base)
        self.assertRegex(base, r"^[^@\s]+:[^@\s]+(?:@sha256:[0-9a-f]{64})?$")
        for digest in re.findall(r"sha256:([0-9a-fA-F]+)", self.text):
            self.assertRegex(digest, r"^[0-9a-f]{64}$", "digest must be 64 lowercase hex")
            self.assertIn(base, match.group(0), "only BASE_IMAGE may carry a digest")

    def test_final_user_is_non_root(self):
        uid = re.search(r"^\s*ARG\s+UID=(\d+)\s*$", self.text, re.M)
        gid = re.search(r"^\s*ARG\s+GID=(\d+)\s*$", self.text, re.M)
        self.assertIsNotNone(uid)
        self.assertIsNotNone(gid)
        self.assertGreater(int(uid.group(1)), 0)
        self.assertGreater(int(gid.group(1)), 0)
        users = re.findall(r"^\s*USER\s+(\S+)\s*$", self.text, re.M)
        self.assertTrue(users, "Dockerfile must switch to a non-root USER")
        self.assertEqual(users[-1], "${UID}:${GID}")
        self.assertNotIn(users[-1], {"root", "0", "0:0", "root:root"})
        self.assertIsNone(re.search(r"^\s*USER\s+(root|0)(:|$)", self.text, re.M))

    def test_read_only_friendly_workdir_and_cache_env(self):
        self.assertRegex(self.text, r"(?m)^\s*WORKDIR\s+/opt/tools\s*$")
        env_lines = "\n".join(
            line for line in self.lines if line.strip().startswith("ENV ")
            or line.strip().startswith("HOME=")
        )
        self.assertIn("HOME=/tmp", self.text)
        self.assertIn("MPLCONFIGDIR=/tmp/matplotlib", self.text)
        self.assertIn("XDG_CACHE_HOME=/tmp/", self.text)
        self.assertTrue(env_lines)
        self.assertNotIn("/root", self.text)

    def test_no_agent_or_model_credentials_and_no_secret_mounts(self):
        forbidden = re.compile(
            r"(API[_-]?KEY|SECRET|PASSWORD|TOKEN|CREDENTIAL|OPENAI|ANTHROPIC|"
            r"GEMINI|CLAUDE|\.ssh|\.aws|\.netrc|docker\.sock|\$HOME|/root/)",
            re.IGNORECASE,
        )
        for lineno, line in enumerate(self.lines, 1):
            if line.lstrip().startswith("#"):
                continue
            self.assertIsNone(
                forbidden.search(line), f"forbidden credential/secret reference at line {lineno}: {line}"
            )
        self.assertNotRegex(self.text, r"(?i)COPY\s+\.\s")
        self.assertNotRegex(self.text, r"(?i)(curl|wget|git\s+clone)")
        self.assertNotRegex(self.text, r"(?i)\bsudo\b")
        self.assertNotRegex(self.text, r"(?i)--privileged")

    def test_apt_install_is_trimmed_and_has_required_tools(self):
        self.assertIn("--no-install-recommends", self.text)
        self.assertIn("rm -rf /var/lib/apt/lists/*", self.text)
        for pkg in ("pandoc", "chromium", "python3", "python3-venv", "fonts-noto-cjk"):
            self.assertRegex(self.text, rf"(?m)^\s+{re.escape(pkg)}\s*\\?$", pkg)

    def test_python_and_mermaid_versions_are_pinned(self):
        req_lines = [
            line.strip()
            for line in REQUIREMENTS.read_text(encoding="utf-8").splitlines()
            if line.strip() and not line.strip().startswith("#")
        ]
        self.assertTrue(req_lines)
        for line in req_lines:
            self.assertRegex(
                line, r"^[A-Za-z0-9_.-]+==[0-9][A-Za-z0-9_.-]*$", f"unpinned requirement: {line}"
            )
        self.assertTrue(any(line.startswith("matplotlib==") for line in req_lines))

        mermaid = re.search(r"^\s*ARG\s+MERMAID_CLI_VERSION=(\d+\.\d+\.\d+)\s*$", self.text, re.M)
        puppeteer = re.search(r"^\s*ARG\s+PUPPETEER_VERSION=(\d+\.\d+\.\d+)\s*$", self.text, re.M)
        self.assertIsNotNone(mermaid)
        self.assertIsNotNone(puppeteer)
        self.assertIn("@mermaid-js/mermaid-cli@${MERMAID_CLI_VERSION}", self.text)
        self.assertIn("puppeteer@${PUPPETEER_VERSION}", self.text)
        self.assertIn("PUPPETEER_SKIP_DOWNLOAD=true", self.text)
        self.assertIn("PUPPETEER_EXECUTABLE_PATH=/usr/bin/chromium", self.text)

    def test_copies_chart_and_defaults_to_help(self):
        self.assertIn("COPY chart.py /opt/tools/chart.py", self.text)
        self.assertIn("COPY requirements.txt /opt/tools/requirements.txt", self.text)
        self.assertIn("COPY mermaid-puppeteer.json /etc/mermaid-puppeteer.json", self.text)
        self.assertRegex(
            self.text,
            r'(?m)^\s*CMD\s+\["python",\s*"chart\.py",\s*"--help"\]\s*$',
        )

    def test_mermaid_config_is_non_root_chromium_without_download(self):
        config = json.loads(MERMAID_CONFIG.read_text(encoding="utf-8"))
        self.assertEqual(config["executablePath"], "/usr/bin/chromium")
        self.assertIn("--no-sandbox", config["args"])
        self.assertIn("--disable-dev-shm-usage", config["args"])


class ChartStaticSafetyTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = CHART.read_text(encoding="utf-8")
        cls.tree = ast.parse(cls.source)

    def test_no_shell_eval_or_dynamic_code(self):
        forbidden_names = {"eval", "exec", "compile", "__import__", "input"}
        forbidden_attrs = {
            "system",
            "popen",
            "execv",
            "execve",
            "execl",
            "execlp",
            "execvp",
            "spawnv",
            "spawnl",
            "fork",
        }
        for node in ast.walk(self.tree):
            if isinstance(node, ast.Import):
                for alias in node.names:
                    self.assertNotIn(alias.name.split(".")[0], {"subprocess", "pickle", "marshal"})
            elif isinstance(node, ast.ImportFrom):
                self.assertNotIn((node.module or "").split(".")[0], {"subprocess", "pickle", "marshal"})
            elif isinstance(node, ast.Call):
                if isinstance(node.func, ast.Name):
                    self.assertNotIn(node.func.id, forbidden_names)
                elif isinstance(node.func, ast.Attribute):
                    base = node.func.value
                    if isinstance(base, ast.Name) and base.id == "os":
                        self.assertNotIn(node.func.attr, forbidden_attrs)
                for keyword in node.keywords:
                    if keyword.arg == "shell":
                        self.fail("shell= keyword is not allowed")

    def test_matplotlib_is_imported_lazily(self):
        top_level_modules = set()
        for node in self.tree.body:
            if isinstance(node, ast.Import):
                top_level_modules.update(alias.name.split(".")[0] for alias in node.names)
            elif isinstance(node, ast.ImportFrom):
                top_level_modules.add((node.module or "").split(".")[0])
        self.assertNotIn("matplotlib", top_level_modules)
        self.assertIn("def _import_pyplot", self.source)

    def test_output_root_is_enforced(self):
        self.assertIn('ATTACHMENTS_ROOT = Path("/vault/attachments")', self.source)
        self.assertIn("def validate_output_path", self.source)


class OutputPathValidationTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mod = load_chart_module()

    def test_allows_png_and_svg_under_root(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "attachments"
            root.mkdir()
            resolved = self.mod.validate_output_path(str(root / "chart.png"), root=root)
            self.assertEqual(resolved, (root / "chart.png").resolve())
            nested = self.mod.validate_output_path(str(root / "sub/dir/chart.svg"), root=root)
            self.assertEqual(nested, (root / "sub/dir/chart.svg").resolve())
            relative = self.mod.validate_output_path("attachments/chart.png", root=root)
            self.assertEqual(relative, (root / "chart.png").resolve())

    def test_rejects_traversal_prefix_and_extension(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            root = base / "attachments"
            root.mkdir()
            bad_paths = [
                str(base / "evil.png"),
                str(root / ".." / "evil.png"),
                str(base / "attachments-evil" / "x.png"),
                str(root / "chart.txt"),
                str(root),
                str(root) + "/",
                "evil.png",
                "",
                "   ",
            ]
            for raw in bad_paths:
                with self.subTest(path=raw):
                    with self.assertRaises(self.mod.ChartError) as ctx:
                        self.mod.validate_output_path(raw, root=root)
                    self.assertEqual(ctx.exception.code, "invalid_output_path")

    def test_rejects_symlink_escapes(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            root = base / "attachments"
            outside = base / "outside"
            root.mkdir()
            outside.mkdir()
            (outside / "secret.png").write_bytes(b"not a chart")
            (root / "dir-link").symlink_to(outside, target_is_directory=True)
            (root / "file-link.png").symlink_to(outside / "secret.png")

            for raw in (
                str(root / "dir-link" / "chart.png"),
                str(root / "file-link.png"),
            ):
                with self.subTest(path=raw):
                    with self.assertRaises(self.mod.ChartError) as ctx:
                        self.mod.validate_output_path(raw, root=root)
                    self.assertEqual(ctx.exception.code, "invalid_output_path")

            link_root = base / "attachments-link"
            link_root.symlink_to(outside, target_is_directory=True)
            with self.assertRaises(self.mod.ChartError) as ctx:
                self.mod.validate_output_path(str(link_root / "chart.png"), root=link_root)
            self.assertEqual(ctx.exception.code, "invalid_output_path")

    def test_rejects_nul_byte(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "attachments"
            root.mkdir()
            with self.assertRaises(self.mod.ChartError) as ctx:
                self.mod.validate_output_path(str(root / "a.png") + "\x00.png", root=root)
            self.assertEqual(ctx.exception.code, "invalid_output_path")

    def test_input_path_allows_only_csv_under_vault(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            vault = base / "vault"
            inbox = vault / "00-inbox"
            outside = base / "outside"
            inbox.mkdir(parents=True)
            outside.mkdir()
            good = inbox / "data.csv"
            good.write_text("label,value\na,1\n", encoding="utf-8")
            (outside / "secret.csv").write_text("label,value\na,1\n", encoding="utf-8")
            (vault / "note.md").write_text("x", encoding="utf-8")
            (inbox / "link.csv").symlink_to(outside / "secret.csv")

            resolved = self.mod.validate_input_path(str(good), vault_root=vault)
            self.assertEqual(resolved, good.resolve())
            relative = self.mod.validate_input_path("00-inbox/data.csv", vault_root=vault)
            self.assertEqual(relative, good.resolve())

            bad = [
                str(outside / "secret.csv"),
                str(vault / ".." / "outside" / "secret.csv"),
                str(vault / "note.md"),
                str(vault / "missing.csv"),
                str(inbox / "link.csv"),
                str(vault),
                "00-inbox/../note.md",
                "",
            ]
            for raw in bad:
                with self.subTest(path=raw):
                    with self.assertRaises(self.mod.ChartError) as ctx:
                        self.mod.validate_input_path(raw, vault_root=vault)
                    self.assertEqual(ctx.exception.code, "invalid_input_path")


class ChartDataValidationTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mod = load_chart_module()

    def test_accepts_allowlisted_shapes(self):
        bar = self.mod.parse_chart_data(
            "bar", {"labels": ["a", "b"], "values": [1, 2]}
        )
        self.assertEqual(bar["series"][0]["values"], [1.0, 2.0])
        line = self.mod.parse_chart_data(
            "line",
            {
                "labels": ["a", "b"],
                "series": [
                    {"name": "one", "values": [1, 2]},
                    {"name": "two", "values": [3, 4]},
                ],
            },
        )
        self.assertEqual(len(line["series"]), 2)
        pie = self.mod.parse_chart_data("pie", {"labels": ["a", "b"], "values": [3, 7]})
        self.assertEqual(pie["values"], [3.0, 7.0])
        scatter = self.mod.parse_chart_data("scatter", {"points": [[1, 2], [3.5, 4]]})
        self.assertEqual(scatter["series"][0]["points"], [[1.0, 2.0], [3.5, 4.0]])
        histogram = self.mod.parse_chart_data("histogram", {"values": [1, 2, 3], "bins": 5})
        self.assertEqual(histogram["bins"], 5)

    def test_parses_csv_table_safely(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "data.csv"
            path.write_text(
                "月份,注音,無蝦米\n一月,72,65\n二月,78,70\n",
                encoding="utf-8-sig",
            )
            data = self.mod.load_csv_data(path)
            self.assertEqual(data["labels"], ["一月", "二月"])
            self.assertEqual(
                data["series"],
                [
                    {"name": "注音", "values": [72.0, 78.0]},
                    {"name": "無蝦米", "values": [65.0, 70.0]},
                ],
            )
            parsed = self.mod.parse_chart_data("bar", data)
            self.assertEqual(len(parsed["series"]), 2)

        bad_csvs = [
            "only-header",
            "label\n一月\n",
            "label,value\n一月,abc\n",
            "label,value\n一月,nan\n",
            "label,value\n一月,1,2\n",
            "label,value\n",
            "," + ",".join(f"n{i}" for i in range(13)) + "\n" + "a," + ",".join("1" for _ in range(13)) + "\n",
        ]
        for content in bad_csvs:
            with self.subTest(content=content[:40]):
                with tempfile.TemporaryDirectory() as tmp:
                    path = Path(tmp) / "bad.csv"
                    path.write_text(content, encoding="utf-8")
                    with self.assertRaises(self.mod.ChartError) as ctx:
                        self.mod.load_csv_data(path)
                    self.assertEqual(ctx.exception.code, "invalid_data")

    def test_csv_errors_and_large_file_are_invalid_data(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "huge.csv"
            path.write_bytes(b"label,value\n" + b"a,1\n" * 300000)
            with self.assertRaises(self.mod.ChartError) as ctx:
                self.mod.load_csv_data(path)
            self.assertEqual(ctx.exception.code, "invalid_data")

            huge_field = Path(tmp) / "field.csv"
            huge_field.write_text("label,value\n" + "a" * 140000 + ",1\n", encoding="utf-8")
            with self.assertRaises(self.mod.ChartError) as ctx:
                self.mod.load_csv_data(huge_field)
            self.assertEqual(ctx.exception.code, "invalid_data")

    def test_rejects_bad_shapes_and_limits(self):
        cases = [
            ("donut", {"values": [1]}),
            ("bar", {"labels": ["a"], "values": [1, 2]}),
            ("bar", {"series": []}),
            ("bar", {"series": [{"name": "x", "values": [1]}] * 13}),
            ("bar", {"labels": ["a"] * 101, "values": [1] * 101}),
            ("bar", {"values": [True, 2]}),
            ("bar", {"values": [float("nan")]}),
            ("bar", {"values": []}),
            ("line", {"series": [{"values": [1, 2]}, {"values": [1]}]}),
            ("pie", {"labels": ["a", "b"], "values": [1, -2]}),
            ("pie", {"labels": ["a", "b"], "values": [0, 0]}),
            ("pie", {"labels": ["a"], "values": [1, 2]}),
            ("scatter", {"points": [[1, 2, 3]]}),
            ("scatter", {"points": []}),
            ("histogram", {"values": [1, 2], "bins": 0}),
            ("histogram", {"values": [1, 2], "bins": 101}),
            ("histogram", {"values": ["x"]}),
        ]
        for chart_type, data in cases:
            with self.subTest(chart_type=chart_type, data=data):
                with self.assertRaises(self.mod.ChartError):
                    self.mod.parse_chart_data(chart_type, data)


class ChartCliTest(unittest.TestCase):
    def run_cli(self, *args: str, stdin: str | None = None) -> subprocess.CompletedProcess:
        return subprocess.run(
            [sys.executable, str(CHART), *args],
            input=stdin,
            capture_output=True,
            text=True,
            timeout=20,
            check=False,
        )

    def assert_json_error(self, proc: subprocess.CompletedProcess, code: str, exit_code: int = 2):
        self.assertEqual(proc.returncode, exit_code, proc.stderr)
        self.assertEqual(proc.stdout, "")
        payload = json.loads(proc.stderr)
        self.assertFalse(payload["ok"])
        self.assertEqual(payload["error"]["code"], code)
        self.assertTrue(payload["error"]["message"])
        return payload

    def test_help_works_without_matplotlib(self):
        proc = self.run_cli("--help")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        for token in (
            "--type",
            "--data",
            "--input",
            "--output",
            "/vault/attachments/",
            "bar",
            "line",
            "pie",
            "scatter",
            "histogram",
        ):
            self.assertIn(token, proc.stdout)
        self.assertNotIn("Traceback", proc.stderr)

    def test_rejects_invalid_chart_type(self):
        proc = self.run_cli(
            "--type",
            "donut",
            "--data",
            '{"values":[1,2]}',
            "--output",
            "/vault/attachments/chart.png",
        )
        payload = self.assert_json_error(proc, "invalid_arguments")
        self.assertIn("donut", payload["error"]["message"])

    def test_rejects_bad_output_paths(self):
        bad_outputs = [
            "/tmp/evil.png",
            "/vault/evil.png",
            "/vault/attachments/../evil.png",
            "/vault/attachments-evil/x.png",
            "/vault/attachments/chart.txt",
            "/vault/attachments",
            "/vault/attachments/",
            "evil.png",
        ]
        for output in bad_outputs:
            with self.subTest(output=output):
                proc = self.run_cli(
                    "--type",
                    "bar",
                    "--data",
                    '{"labels":["a"],"values":[1]}',
                    "--output",
                    output,
                )
                self.assert_json_error(proc, "invalid_output_path")

    def test_rejects_bad_data_before_importing_matplotlib(self):
        for data in (
            "{not json",
            "[]",
            '{"values":[NaN]}',
            '{"values":[Infinity]}',
            '{"labels":["a"],"values":[1,2]}',
            '{"labels":["a"],"values":["x"]}',
            '{"values":[]}',
        ):
            with self.subTest(data=data):
                proc = self.run_cli(
                    "--type",
                    "bar",
                    "--data",
                    data,
                    "--output",
                    "/vault/attachments/chart.png",
                )
                self.assert_json_error(proc, "invalid_data")

    def test_rejects_bad_options_and_missing_arguments(self):
        proc = self.run_cli(
            "--type",
            "bar",
            "--data",
            '{"values":[1]}',
            "--output",
            "/vault/attachments/chart.png",
            "--width",
            "100",
        )
        self.assert_json_error(proc, "invalid_option")

        proc = self.run_cli(
            "--type",
            "bar",
            "--data",
            '{"values":[1]}',
            "--output",
            "/vault/attachments/chart.png",
            "--width",
            "30",
            "--height",
            "30",
            "--dpi",
            "600",
        )
        self.assert_json_error(proc, "invalid_option")

        proc = self.run_cli("--type", "bar", "--data", "{}")
        self.assert_json_error(proc, "invalid_arguments")

    def test_rejects_bad_input_paths(self):
        for input_path in (
            "/tmp/data.csv",
            "/vault/../etc/data.csv",
            "/vault/00-inbox/data.txt",
            "/vault/00-inbox/missing.csv",
            "data.csv",
        ):
            with self.subTest(input=input_path):
                proc = self.run_cli(
                    "--input",
                    input_path,
                    "--output",
                    "/vault/attachments/chart.png",
                )
                self.assert_json_error(proc, "invalid_input_path")

    def test_rejects_data_and_input_together(self):
        proc = self.run_cli(
            "--data",
            '{"values":[1]}',
            "--input",
            "/vault/00-inbox/data.csv",
            "--output",
            "/vault/attachments/chart.png",
        )
        self.assert_json_error(proc, "invalid_arguments")

    def test_stdin_data_validation(self):
        proc = self.run_cli(
            "--type",
            "pie",
            "--data",
            "-",
            "--output",
            "/vault/attachments/pie.png",
            stdin='{"labels":["a"],"values":[-1]}',
        )
        self.assert_json_error(proc, "invalid_data")

    def test_missing_matplotlib_is_structured_if_absent(self):
        try:
            import matplotlib  # noqa: F401
        except Exception:
            proc = self.run_cli(
                "--type",
                "bar",
                "--data",
                '{"labels":["a"],"values":[1]}',
                "--output",
                "/vault/attachments/chart.png",
            )
            # On hosts without /vault, output directory creation may fail before
            # the lazy import; both outcomes are structured errors, never a traceback.
            self.assertIn(proc.returncode, {1, 3}, proc.stderr)
            payload = json.loads(proc.stderr)
            self.assertFalse(payload["ok"])
            self.assertIn(
                payload["error"]["code"],
                {"matplotlib_unavailable", "output_write_failed"},
            )
        else:
            self.skipTest("matplotlib installed; rendering path is covered in Docker env")


class ReadmeContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.text = README.read_text(encoding="utf-8")

    def test_documents_hardening_flags(self):
        for token in (
            "--rm",
            "--read-only",
            "--tmpfs /tmp",
            "--cap-drop ALL",
            "--security-opt no-new-privileges",
            "--network none",
            "--memory",
            "--cpus",
            "--pids-limit",
            "--user",
            '-v "$VAULT":/vault:rw',
            "timeout",
            "--build-arg",
            "docker build",
        ):
            self.assertIn(token, self.text, token)

    def test_documents_mount_and_daemon_boundaries(self):
        lowered = self.text.lower()
        self.assertTrue("docker.sock" in lowered or "docker socket" in lowered or "docker socket" in self.text)
        self.assertIn("$HOME", self.text)
        self.assertIn("自動啟動", self.text)
        self.assertIn("Colima", self.text)
        self.assertIn("docker_unavailable", self.text)
        self.assertNotIn("改用本機 matplotlib", self.text)
        self.assertNotIn("直接執行 `python3 chart.py", self.text)
        self.assertNotIn("host Python", self.text.replace("不在 host 改用 Python", ""))

    def test_documents_output_embed_and_pending_state(self):
        self.assertIn("/vault/attachments/chart.png", self.text)
        self.assertIn("![[chart.png]]", self.text)
        self.assertIn("mmdc", self.text)
        self.assertIn("mermaid", self.text.lower())
        self.assertIn("pandoc", self.text.lower())
        self.assertIn("尚未驗證", self.text)
        self.assertIn("--input", self.text)
        self.assertIn("python chart.py", self.text)
        self.assertIn("/opt/tools", self.text)

    def test_documents_digest_pinning_with_placeholder_or_valid_digest(self):
        self.assertIn("docker image inspect", self.text)
        self.assertIn("sha256", self.text)
        self.assertIn("digest", self.text.lower())
        self.assertTrue(
            "<實際 digest>" in self.text or re.search(r"sha256:[0-9a-f]{64}", self.text),
            "README should record a real digest or keep the pending placeholder",
        )
        for digest in re.findall(r"sha256:([0-9a-fA-F]+)", self.text):
            self.assertRegex(digest, r"^[0-9a-f]{64}$", "any real digest must be 64 lowercase hex")


if __name__ == "__main__":
    unittest.main()
