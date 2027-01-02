#!/usr/bin/env python3
"""End-to-end tests for skills/yabomish-settings/SKILL.md workflow (issue #61).

All mutating operations target a throwaway UserDefaults domain passed via
--domain and use --no-broadcast. Real stable/dev/nano domains are never
modified. The domain is removed with `defaults delete` in tearDown.
"""

from __future__ import annotations

import json
import os
import plistlib
import re
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CLI = ROOT / "tools/yabomishctl.py"
SKILL_PATH = ROOT / "skills/yabomish-settings/SKILL.md"
SCHEMA_PATH = ROOT / "docs/settings-schema.json"
GEN_PREFS = ROOT / "tools/gen_prefs_table.py"
DEFAULTS = "/usr/bin/defaults"

REAL_DOMAINS = {
    "com.yabomishim.inputmethod.YabomishIM",
    "com.yabomishim.inputmethod.YabomishIMDev",
    "com.yabomishim.inputmethod.YabomishIMNano",
}
PROFILE_IDS = {
    "writing",
    "speed-typing",
    "local-ai",
    "low-distraction",
    "english-bilingual",
    "debug",
}
RISKY_KEYS = {
    "aiBaseURL",
    "aiCommand",
    "allowSecureInput",
    "currentContext",
    "mcpVaultPath",
    "syncFolder",
}

sys.path.insert(0, str(ROOT / "tools"))
import yabomishctl as yc  # noqa: E402


class IsolatedDomainTestCase(unittest.TestCase):
    """Base class giving each test a unique throwaway defaults domain."""

    def setUp(self):
        self.domain = f"com.yabomishctl.skilltest.{uuid.uuid4().hex[:12]}"
        self.assertNotIn(self.domain, REAL_DOMAINS)
        self._tmpdir = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmpdir.name)

    def tearDown(self):
        try:
            subprocess.run(
                [DEFAULTS, "delete", self.domain],
                capture_output=True,
                check=False,
            )
        finally:
            # macOS 27 may leave an empty plist behind after `defaults delete`.
            plist = Path.home() / "Library/Preferences" / f"{self.domain}.plist"
            try:
                plist.unlink()
            except OSError:
                pass
            self._tmpdir.cleanup()

    def run_cli(self, *args, expect=0, input_text=None, timeout=10):
        args = [str(a) for a in args]
        if "--domain" in args:
            domain = args[args.index("--domain") + 1]
            self.assertNotIn(domain, REAL_DOMAINS, f"refusing real domain: {domain}")
            self.assertEqual(domain, self.domain, "write/domain override must use isolated domain")
        cmd = [sys.executable, str(CLI), *args]
        proc = subprocess.run(
            cmd,
            cwd=ROOT,
            input=input_text,
            capture_output=True,
            text=True,
            timeout=timeout,
        )
        self.assertEqual(
            proc.returncode,
            expect,
            f"{cmd}: rc={proc.returncode}\nstdout={proc.stdout}\nstderr={proc.stderr}",
        )
        return proc

    def run_json(self, *args, expect=0, **kwargs):
        args = [str(a) for a in args]
        if "--json" not in args:
            args.append("--json")
        proc = self.run_cli(*args, expect=expect, **kwargs)
        try:
            return json.loads(proc.stdout)
        except json.JSONDecodeError as exc:
            self.fail(f"CLI did not emit JSON for {args}: {exc}\nstdout={proc.stdout}\nstderr={proc.stderr}")

    def raw_domain(self, domain=None):
        proc = subprocess.run(
            [DEFAULTS, "export", domain or self.domain, "-"],
            capture_output=True,
        )
        if proc.returncode != 0 or not proc.stdout.strip():
            return {}
        data = plistlib.loads(proc.stdout)
        self.assertIsInstance(data, dict)
        return dict(data)


class SafeWorkflowTest(IsolatedDomainTestCase):
    def test_skill_safe_workflow_end_to_end(self):
        iso = self.domain

        # schema --json
        schema_resp = self.run_json("schema", "--json")
        self.assertTrue(schema_resp["ok"])
        schema = schema_resp["schema"]
        self.assertEqual(len(schema["keys"]), 103)
        self.assertEqual(set(schema["profiles"]), PROFILE_IDS)
        self.assertEqual(
            schema["suites"],
            {
                "stable": {
                    "domain": "com.yabomishim.inputmethod.YabomishIM",
                    "data_dir": "~/Library/Application Support/Yabomish",
                },
                "dev": {
                    "domain": "com.yabomishim.inputmethod.YabomishIMDev",
                    "data_dir": "~/Library/Application Support/YabomishDev",
                },
                "nano": {
                    "domain": "com.yabomishim.inputmethod.YabomishIMNano",
                    "data_dir": "~/Library/Application Support/YabomishNano",
                },
            },
        )

        # get --suite dev --json (read-only against the real dev suite)
        dev_get = self.run_json("get", "--suite", "dev", "--json")
        self.assertTrue(dev_get["ok"])
        self.assertEqual(dev_get["suite"], "dev")
        self.assertEqual(dev_get["domain"], "com.yabomishim.inputmethod.YabomishIMDev")
        self.assertEqual(len(dev_get["keys"]), 103)
        self.assertEqual(dev_get["keys"]["aiAPIKey"]["value"], "[REDACTED]")
        self.assertTrue(dev_get["keys"]["aiAPIKey"]["sensitive"])
        self.assertIn(dev_get["keys"]["panelPosition"]["source"], {"explicit", "default"})

        # validate (isolation keeps diff against the throwaway domain)
        val = self.run_json("validate", "panelPosition=fixed", "--domain", iso)
        self.assertTrue(val["ok"])
        self.assertEqual(val["errors"], [])
        self.assertEqual(val["would_write"], ["panelPosition"])
        self.assertEqual(self.raw_domain(), {})

        # set --dry-run
        dry = self.run_json("set", "panelPosition", "fixed", "--domain", iso, "--dry-run", "--no-broadcast")
        self.assertTrue(dry["ok"])
        self.assertTrue(dry["dry_run"])
        self.assertFalse(dry["written"])
        self.assertFalse(dry["broadcasted"])
        self.assertEqual(
            [(c["key"], c["operation"], c["to"]) for c in dry["changes"]],
            [("panelPosition", "set", "fixed")],
        )
        before_set = self.run_json("get", "panelPosition", "--domain", iso)
        self.assertFalse(before_set["keys"]["panelPosition"]["present"])
        self.assertEqual(before_set["keys"]["panelPosition"]["value"], "cursor")

        # set (write to isolated domain)
        set_res = self.run_json("set", "panelPosition", "fixed", "--domain", iso, "--no-broadcast")
        self.assertTrue(set_res["ok"])
        self.assertTrue(set_res["written"])
        self.assertFalse(set_res["broadcasted"])
        got = self.run_json("get", "panelPosition", "--domain", iso)
        self.assertTrue(got["keys"]["panelPosition"]["present"])
        self.assertEqual(got["keys"]["panelPosition"]["value"], "fixed")
        self.assertEqual(got["keys"]["panelPosition"]["source"], "explicit")

        # apply --from settings.json --dry-run
        settings_path = self.tmp / "settings.json"
        settings_path.write_text(
            json.dumps({"fixedAlignment": "left", "afmCandidateCount": 2}),
            encoding="utf-8",
        )
        apply_dry = self.run_json(
            "apply", "--from", settings_path, "--domain", iso, "--dry-run", "--no-broadcast"
        )
        self.assertTrue(apply_dry["ok"])
        self.assertTrue(apply_dry["dry_run"])
        self.assertFalse(apply_dry["written"])
        self.assertFalse(apply_dry["broadcasted"])
        self.assertEqual(
            {c["key"] for c in apply_dry["changes"]},
            {"fixedAlignment", "afmCandidateCount"},
        )
        unchanged = self.run_json("get", "fixedAlignment", "afmCandidateCount", "--domain", iso)
        self.assertFalse(unchanged["keys"]["fixedAlignment"]["present"])
        self.assertFalse(unchanged["keys"]["afmCandidateCount"]["present"])

        # Sensitive key present before backup (simulated legacy plist entry):
        # CLI is read-only for aiAPIKey; backup must exclude it and get must redact it.
        secret = "sk-skill-workflow-secret-DO-NOT-LEAK"
        denied = self.run_json(
            "set", "aiAPIKey", secret, "--domain", iso, "--no-broadcast", expect=1
        )
        self.assertFalse(denied["ok"])
        self.assertIn("not writable", " ".join(denied["errors"]))
        self.assertNotIn(secret, json.dumps(denied))
        yc.DefaultsBackend(iso).replace_all({**self.raw_domain(), "aiAPIKey": secret})

        # backup --out before.json
        backup_path = self.tmp / "before.json"
        backup_resp = self.run_json("backup", "--out", backup_path, "--domain", iso)
        self.assertTrue(backup_resp["ok"])
        self.assertEqual(backup_resp["excluded_sensitive"], ["aiAPIKey"])
        self.assertEqual(stat.S_IMODE(backup_path.stat().st_mode), 0o600)
        backup_text = backup_path.read_text(encoding="utf-8")
        self.assertNotIn(secret, backup_text)
        backup = json.loads(backup_text)
        self.assertEqual(backup["domain"], iso)
        self.assertEqual(backup["present"], {"panelPosition": "fixed"})
        self.assertNotIn("aiAPIKey", backup["present"])
        self.assertNotIn("aiAPIKey", backup["absent"])

        # profile list / show
        listed = self.run_json("profile", "list")
        self.assertTrue(listed["ok"])
        self.assertEqual({p["id"] for p in listed["profiles"]}, PROFILE_IDS)
        self.assertEqual(len(listed["profiles"]), 6)
        shown = self.run_json("profile", "show", "speed-typing")
        self.assertTrue(shown["ok"])
        self.assertEqual(shown["id"], "speed-typing")
        expected_profile_keys = schema["profiles"]["speed-typing"]["keys"]
        self.assertEqual(set(shown["keys"]), set(expected_profile_keys))
        self.assertFalse(set(expected_profile_keys) & RISKY_KEYS)
        self.assertNotIn("aiAPIKey", expected_profile_keys)

        # profile apply --dry-run
        prof_dry = self.run_json(
            "profile", "apply", "speed-typing", "--domain", iso, "--dry-run", "--no-broadcast"
        )
        self.assertTrue(prof_dry["ok"])
        self.assertTrue(prof_dry["dry_run"])
        self.assertFalse(prof_dry["written"])
        self.assertFalse(prof_dry["broadcasted"])
        self.assertEqual({c["key"] for c in prof_dry["changes"]}, set(expected_profile_keys))
        still = self.run_json("get", "panelPosition", "cursorHorizontal", "--domain", iso)
        self.assertEqual(still["keys"]["panelPosition"]["value"], "fixed")
        self.assertFalse(still["keys"]["cursorHorizontal"]["present"])

        # profile apply (write to isolated domain)
        prof_res = self.run_json(
            "profile", "apply", "speed-typing", "--domain", iso, "--no-broadcast"
        )
        self.assertTrue(prof_res["ok"])
        self.assertTrue(prof_res["written"])
        self.assertFalse(prof_res["broadcasted"])
        self.assertEqual(prof_res["profile"], "speed-typing")
        effective = self.run_json("get", *sorted(expected_profile_keys), "--domain", iso)
        for key, value in expected_profile_keys.items():
            self.assertTrue(effective["keys"][key]["present"], key)
            self.assertEqual(effective["keys"][key]["value"], value, key)
            self.assertEqual(effective["keys"][key]["source"], "explicit", key)

        # Post-backup keys not touched by the profile (must be deleted by restore).
        for key, value in (("autoCommit", "true"), ("fixedAlignment", "right")):
            res = self.run_json("set", key, value, "--domain", iso, "--no-broadcast")
            self.assertTrue(res["ok"])
            self.assertTrue(res["written"])

        # restore before.json --dry-run
        restore_dry = self.run_json(
            "restore", backup_path, "--domain", iso, "--dry-run", "--no-broadcast"
        )
        self.assertTrue(restore_dry["ok"])
        self.assertTrue(restore_dry["dry_run"])
        self.assertFalse(restore_dry["written"])
        self.assertFalse(restore_dry["broadcasted"])
        changes = {c["key"]: c for c in restore_dry["changes"]}
        post_keys = (set(expected_profile_keys) - {"panelPosition"}) | {"autoCommit", "fixedAlignment"}
        self.assertEqual(set(changes), post_keys | {"panelPosition"})
        self.assertEqual(changes["panelPosition"]["operation"], "set")
        self.assertEqual(changes["panelPosition"]["from"], "cursor")
        self.assertEqual(changes["panelPosition"]["to"], "fixed")
        for key in post_keys:
            self.assertEqual(changes[key]["operation"], "delete", key)

        # restore (write to isolated domain)
        restore_res = self.run_json(
            "restore", backup_path, "--domain", iso, "--no-broadcast"
        )
        self.assertTrue(restore_res["ok"])
        self.assertTrue(restore_res["written"])
        self.assertFalse(restore_res["broadcasted"])
        after_keys = sorted(post_keys | {"panelPosition", "aiAPIKey"})
        after = self.run_json("get", *after_keys, "--domain", iso)
        self.assertTrue(after["keys"]["panelPosition"]["present"])
        self.assertEqual(after["keys"]["panelPosition"]["value"], "fixed")
        self.assertEqual(after["keys"]["panelPosition"]["source"], "explicit")
        for key in post_keys:
            self.assertFalse(after["keys"][key]["present"], key)
        self.assertEqual(after["keys"]["aiAPIKey"]["value"], "[REDACTED]")
        self.assertTrue(after["keys"]["aiAPIKey"]["present"])
        raw = self.raw_domain()
        self.assertEqual(raw, {"panelPosition": "fixed", "aiAPIKey": secret})


class SensitiveAndRiskTest(IsolatedDomainTestCase):
    def test_sensitive_ai_api_key_redaction_and_backup_exclusion(self):
        iso = self.domain
        secret = "sk-sensitive-test-secret-12345"
        other_secret = "sk-sensitive-other-secret-67890"

        denied = self.run_json(
            "set", "aiAPIKey", secret, "--domain", iso, "--no-broadcast", expect=1
        )
        self.assertFalse(denied["ok"])
        self.assertIn("not writable", " ".join(denied["errors"]))
        self.assertNotIn(secret, json.dumps(denied))
        self.assertEqual(self.raw_domain(), {})
        # CLI cannot write aiAPIKey (Keychain/GUI authority); simulate legacy plist value for read/backup checks.
        yc.DefaultsBackend(iso).replace_all({"aiAPIKey": secret})
        self.assertEqual(self.raw_domain()["aiAPIKey"], secret)

        denied_again = self.run_json(
            "set", "aiAPIKey", other_secret, "--domain", iso, "--no-broadcast", expect=1
        )
        self.assertFalse(denied_again["ok"])
        self.assertIn("not writable", " ".join(denied_again["errors"]))
        self.assertEqual(self.raw_domain()["aiAPIKey"], secret)

        got_json = self.run_json("get", "aiAPIKey", "--domain", iso)
        self.assertEqual(got_json["keys"]["aiAPIKey"]["value"], "[REDACTED]")
        self.assertTrue(got_json["keys"]["aiAPIKey"]["sensitive"])
        self.assertTrue(got_json["keys"]["aiAPIKey"]["present"])
        self.assertNotIn(secret, json.dumps(got_json))

        got_human = self.run_cli("get", "aiAPIKey", "--domain", iso)
        self.assertIn("[REDACTED]", got_human.stdout)
        self.assertNotIn(secret, got_human.stdout + got_human.stderr)

        val_denied = self.run_json(
            "validate", f"aiAPIKey={other_secret}", "--domain", iso, expect=1
        )
        self.assertFalse(val_denied["ok"])
        self.assertIn("not writable", " ".join(val_denied["errors"]))
        self.assertNotIn(other_secret, json.dumps(val_denied))
        self.assertNotIn(secret, json.dumps(val_denied))

        backup_path = self.tmp / "sensitive-backup.json"
        bres = self.run_json("backup", "--out", backup_path, "--domain", iso)
        self.assertTrue(bres["ok"])
        self.assertEqual(bres["excluded_sensitive"], ["aiAPIKey"])
        self.assertEqual(stat.S_IMODE(backup_path.stat().st_mode), 0o600)
        backup_text = backup_path.read_text(encoding="utf-8")
        self.assertNotIn(secret, backup_text)
        backup = json.loads(backup_text)
        self.assertNotIn("aiAPIKey", backup["present"])
        self.assertNotIn("aiAPIKey", backup["absent"])

        schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
        sensitive = {k for k, e in schema["keys"].items() if e.get("sensitive")}
        self.assertEqual(sensitive, {"aiAPIKey"})
        for name, profile in schema["profiles"].items():
            for key in profile.get("keys", {}):
                self.assertNotIn(key, sensitive, f"{name} contains sensitive {key}")
                self.assertNotIn(key, RISKY_KEYS, f"{name} contains risky {key}")

    def test_risky_keys_require_allow_risky_and_never_execute(self):
        iso = self.domain
        schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
        risky = sorted(k for k, e in schema["keys"].items() if e.get("risky"))
        self.assertEqual(risky, sorted(RISKY_KEYS))

        marker = self.tmp / "ai-command-should-not-run"
        values = {
            "aiBaseURL": "http://127.0.0.1:11434/v1",
            "aiCommand": f"/usr/bin/touch {marker}",
            "allowSecureInput": "true",
            "currentContext": "tw",
            "mcpVaultPath": str(self.tmp),
            "syncFolder": str(self.tmp / "sync"),
        }
        self.assertEqual(set(values), set(risky))

        for key in risky:
            res = self.run_json(
                "set", key, values[key], "--domain", iso, "--no-broadcast", expect=1
            )
            self.assertFalse(res["ok"], key)
            joined = " ".join(res["errors"])
            self.assertIn(key, joined)
            self.assertIn("--allow-risky", joined)
        self.assertEqual(self.raw_domain(), {})
        self.assertFalse(marker.exists())

        val_denied = self.run_json(
            "validate", "allowSecureInput=true", "--domain", iso, expect=1
        )
        self.assertFalse(val_denied["ok"])
        self.assertTrue(any("--allow-risky" in e for e in val_denied["errors"]))
        val_ok = self.run_json(
            "validate", "allowSecureInput=true", "--domain", iso, "--allow-risky"
        )
        self.assertTrue(val_ok["ok"])
        self.assertEqual(val_ok["would_write"], ["allowSecureInput"])

        for key in risky:
            res = self.run_json(
                "set", key, values[key], "--domain", iso, "--no-broadcast", "--allow-risky"
            )
            self.assertTrue(res["ok"], (key, res))
            self.assertTrue(res["written"], key)
            self.assertFalse(res["broadcasted"], key)
        self.assertFalse(marker.exists())

        got = self.run_json("get", *risky, "--domain", iso)
        for key in risky:
            self.assertTrue(got["keys"][key]["present"], key)
        self.assertEqual(got["keys"]["aiCommand"]["value"], values["aiCommand"])
        self.assertEqual(got["keys"]["aiBaseURL"]["value"], values["aiBaseURL"])
        self.assertEqual(got["keys"]["syncFolder"]["value"], values["syncFolder"])
        self.assertEqual(got["keys"]["currentContext"]["value"], values["currentContext"])
        self.assertEqual(got["keys"]["mcpVaultPath"]["value"], values["mcpVaultPath"])
        self.assertIs(got["keys"]["allowSecureInput"]["value"], True)

        # A backup containing risky keys needs --allow-risky to restore them.
        risky_backup = self.tmp / "risky-backup.json"
        self.assertTrue(self.run_json("backup", "--out", risky_backup, "--domain", iso)["ok"])
        unset = self.run_json(
            "set", "allowSecureInput", "null", "--domain", iso, "--no-broadcast", "--allow-risky"
        )
        self.assertTrue(unset["written"])
        restore_denied = self.run_json(
            "restore", risky_backup, "--domain", iso, "--no-broadcast", expect=1
        )
        self.assertFalse(restore_denied["ok"])
        self.assertTrue(any("--allow-risky" in e for e in restore_denied["errors"]))
        restore_ok = self.run_json(
            "restore", risky_backup, "--domain", iso, "--no-broadcast", "--allow-risky"
        )
        self.assertTrue(restore_ok["ok"])
        self.assertTrue(restore_ok["written"])
        got_again = self.run_json("get", "allowSecureInput", "--domain", iso)
        self.assertIs(got_again["keys"]["allowSecureInput"]["value"], True)


class ProfileDryRunTest(IsolatedDomainTestCase):
    def test_all_six_profiles_dry_run_on_isolated_domain(self):
        iso = self.domain
        schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
        listed = self.run_json("profile", "list")
        self.assertTrue(listed["ok"])
        ids = [p["id"] for p in listed["profiles"]]
        self.assertEqual(len(ids), 6)
        self.assertEqual(set(ids), PROFILE_IDS)

        for pid in sorted(PROFILE_IDS):
            profile = schema["profiles"][pid]
            pkeys = profile["keys"]
            shown = self.run_json("profile", "show", pid)
            self.assertTrue(shown["ok"], pid)
            self.assertEqual(shown["id"], pid)
            self.assertEqual(shown["keys"], pkeys)
            self.assertFalse(set(pkeys) & RISKY_KEYS, pid)
            self.assertNotIn("aiAPIKey", pkeys, pid)
            dry = self.run_json(
                "profile",
                "apply",
                pid,
                "--suite",
                "dev",
                "--domain",
                iso,
                "--dry-run",
                "--no-broadcast",
            )
            self.assertTrue(dry["ok"], (pid, dry))
            self.assertTrue(dry["dry_run"], pid)
            self.assertFalse(dry["written"], pid)
            self.assertFalse(dry["broadcasted"], pid)
            self.assertEqual(dry["profile"], pid)
            self.assertEqual(dry["suite"], "dev")
            self.assertEqual(dry["domain"], iso)
            self.assertEqual({c["key"] for c in dry["changes"]}, set(pkeys), pid)
            for change in dry["changes"]:
                self.assertEqual(change["operation"], "set", (pid, change))
                self.assertEqual(change["to"], pkeys[change["key"]], (pid, change))
        self.assertEqual(self.raw_domain(), {})


class SkillExamplesTest(IsolatedDomainTestCase):
    def test_skill_command_examples_match_cli_and_run_safely(self):
        text = SKILL_PATH.read_text(encoding="utf-8")
        examples = []
        for raw_line in text.splitlines():
            line = raw_line.split("#", 1)[0].strip()
            prefix = "python3 tools/yabomishctl.py "
            if line.startswith(prefix):
                examples.append(line[len(prefix):].strip())

        expected_examples = [
            "schema --json",
            "get --suite dev --json",
            "validate panelPosition=fixed",
            "set panelPosition fixed --dry-run",
            "set panelPosition fixed --suite dev",
            "apply --from settings.json --dry-run",
            "profile list",
            "profile show speed-typing",
            "profile apply speed-typing --suite dev --dry-run",
            "backup --out before.json",
            "restore before.json --dry-run",
            "set debugMode true --suite dev",
        ]
        self.assertEqual(examples, expected_examples)

        settings_path = self.tmp / "settings.json"
        settings_path.write_text(json.dumps({"panelPosition": "cursor"}), encoding="utf-8")
        backup_path = self.tmp / "before.json"

        for example in examples:
            argv = shlex.split(example)
            try:
                parsed = yc.build_parser().parse_args(argv)
            except SystemExit as exc:
                self.fail(f"SKILL.md command rejected by CLI parser: {example!r} ({exc})")
            self.assertTrue(hasattr(parsed, "func"), example)

            run_args = list(argv)
            cmd = run_args[0]
            sub = run_args[1] if cmd == "profile" else None
            if cmd == "apply":
                idx = run_args.index("--from") + 1
                run_args[idx] = str(settings_path)
            elif cmd == "backup":
                idx = run_args.index("--out") + 1
                run_args[idx] = str(backup_path)
            elif cmd == "restore":
                idx = 1
                if run_args[idx] == "before.json":
                    run_args[idx] = str(backup_path)

            mutating = cmd in {"set", "apply", "restore"} or (cmd == "profile" and sub == "apply")
            touches_domain = mutating or cmd in {"validate", "backup"}
            if touches_domain:
                run_args.extend(["--domain", self.domain])
            if mutating:
                run_args.append("--no-broadcast")

            proc = self.run_cli(*run_args, expect=0)
            if "--dry-run" in run_args:
                self.assertIn("dry-run", proc.stdout, example)

        # Inline examples / placeholders documented in SKILL.md.
        self.assertIn("`yabomishctl.py get <key>`", text)
        inline_get = self.run_json("get", "panelPosition", "--domain", self.domain)
        self.assertTrue(inline_get["ok"])
        self.assertIn("panelPosition", inline_get["keys"])

        self.assertIn("`set modeIndicatorStyle null`", text)
        inline_unset = self.run_json(
            "set", "modeIndicatorStyle", "null", "--domain", self.domain, "--no-broadcast"
        )
        self.assertTrue(inline_unset["ok"])

        # gen_prefs_table.py --check is read-only and must report no drift.
        self.assertIn("python3 tools/gen_prefs_table.py --check", text)
        self.assertTrue(GEN_PREFS.is_file())
        gen_check = subprocess.run(
            [sys.executable, str(GEN_PREFS), "--check"],
            cwd=ROOT,
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(
            gen_check.returncode,
            0,
            f"gen_prefs_table.py --check failed:\n{gen_check.stdout}\n{gen_check.stderr}",
        )

        # Compile the documented JXA notification snippet without posting it.
        jxa_match = re.search(r"^osascript -l JavaScript -e '([^']*)'", text, re.MULTILINE)
        self.assertIsNotNone(jxa_match, "SKILL.md JXA notification command not found")
        jxa = jxa_match.group(1)
        osacompile = shutil.which("osacompile")
        if osacompile:
            script = self.tmp / "notify.scpt"
            compiled = subprocess.run(
                [osacompile, "-l", "JavaScript", "-e", jxa, "-o", str(script)],
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertEqual(
                compiled.returncode,
                0,
                f"SKILL.md JXA snippet does not compile:\n{compiled.stdout}\n{compiled.stderr}",
            )


class SkillSafetyTest(unittest.TestCase):
    """Guard against accidental malicious instructions in the skill file."""

    def test_skill_has_no_network_shell_or_risky_execution_examples(self):
        text = SKILL_PATH.read_text(encoding="utf-8")
        # Code fences are checked separately from prose so explanatory Chinese can mention risks.
        blocks = re.findall(r"```(?:bash|sh)?\n(.*?)```", text, flags=re.DOTALL)
        for block in blocks:
            for raw in block.splitlines():
                line = raw.strip()
                if not line or line.startswith("#"):
                    continue
                for token in ("curl ", "wget ", "nc ", "ssh ", "scp ", "rsync ",
                              "eval ", "base64 -d", "rm -rf", "defaults write "):
                    self.assertNotIn(token, line, f"dangerous token {token!r} in skill example: {line}")
                if line.startswith("python3 tools/yabomishctl.py "):
                    self.assertNotIn("--allow-risky", line,
                                     f"skill must not provide a risky write example: {line}")
        # The only osascript block must be the exact distributed-notification snippet.
        osa = [b.strip() for b in blocks if "osascript" in b]
        self.assertEqual(len(osa), 1, "expected exactly one notification osascript snippet")
        self.assertIn("com.yabomish.prefsChanged", osa[0])
        self.assertIn("NSDistributedNotificationCenter", osa[0])
        self.assertNotIn("do shell script", osa[0].lower())


class SkillDiscoverabilityTest(unittest.TestCase):
    """Read-only checks: repo skill frontmatter and discovery/registration facts."""

    def test_frontmatter_and_discoverability_read_only(self):
        self.assertTrue(SKILL_PATH.is_file(), f"missing {SKILL_PATH}")
        text = SKILL_PATH.read_text(encoding="utf-8")
        self.assertTrue(text.startswith("---\n"), "SKILL.md must start with YAML frontmatter")
        fm_end = text.find("\n---", 4)
        self.assertGreater(fm_end, 0, "SKILL.md frontmatter is not terminated")
        frontmatter = {}
        for line in text[4:fm_end].splitlines():
            if ":" in line and not line.startswith((" ", "\t")):
                key, value = line.split(":", 1)
                frontmatter[key.strip()] = value.strip()
        self.assertEqual(frontmatter.get("name"), "yabomish-settings")
        self.assertGreater(len(frontmatter.get("description", "")), 20)

        home = Path.home()
        project_roots = [
            ROOT / ".omp/skills",
            ROOT / ".agents/skills",
            ROOT / ".agent/skills",
            ROOT / ".claude/skills",
            ROOT / ".codex/skills",
            ROOT / ".opencode/skills",
        ]
        user_roots = [
            home / ".omp/agent/skills",
            home / ".agents/skills",
            home / ".agent/skills",
            home / ".claude/skills",
            home / ".codex/skills",
            home / ".config/opencode/skills",
        ]
        agent_dir = os.environ.get("PI_CODING_AGENT_DIR")
        if agent_dir:
            user_roots.insert(0, Path(agent_dir) / "skills")
        profile = os.environ.get("OMP_PROFILE")
        if profile:
            user_roots.append(home / ".omp/profiles" / profile / "agent/skills")

        seen = set()
        discovered = []
        for root in project_roots + user_roots:
            key = str(root)
            if key in seen:
                continue
            seen.add(key)
            candidate = root / "yabomish-settings" / "SKILL.md"
            if candidate.exists():
                discovered.append(str(candidate))

        config_paths = []
        if agent_dir:
            config_paths.append(Path(agent_dir) / "config.yml")
        config_paths.append(home / ".omp/agent/config.yml")
        custom_directories = []
        for config_path in config_paths:
            if config_path.is_file():
                cfg = config_path.read_text(encoding="utf-8", errors="replace")
                for line in cfg.splitlines():
                    if "customDirectories" in line:
                        custom_directories.append(f"{config_path}: {line.strip()}")

        omp = shutil.which("omp")
        registered = []
        omp_total = None
        explicit_skill_flag = None
        if omp:
            proc = subprocess.run(
                [omp, "skill", "list", "--json"],
                cwd=ROOT,
                capture_output=True,
                text=True,
                timeout=10,
            )
            if proc.returncode == 0 and proc.stdout.strip():
                listing = json.loads(proc.stdout)
                skills = listing.get("skills", [])
                omp_total = len(skills)
                for skill in skills:
                    name = skill.get("name", "")
                    file_path = skill.get("filePath")
                    if name == "yabomish-settings" or name.endswith("/yabomish-settings"):
                        registered.append(skill)
                    elif file_path and Path(file_path).resolve() == SKILL_PATH.resolve():
                        registered.append(skill)
            help_proc = subprocess.run(
                [omp, "--help"],
                capture_output=True,
                text=True,
                timeout=10,
            )
            explicit_skill_flag = "--skill=" in help_proc.stdout

        for entry in registered:
            self.assertTrue(Path(entry["filePath"]).is_file(), entry)

        print(
            "\n[discoverability] "
            f"repo_skill={SKILL_PATH.relative_to(ROOT)} "
            f"frontmatter_name={frontmatter.get('name')!r} "
            f"discovered_in_roots={discovered} "
            f"custom_directories={custom_directories} "
            f"omp_available={bool(omp)} "
            f"omp_skill_list_total={omp_total} "
            f"registered={bool(registered)} "
            f"explicit_skill_flag_supported={explicit_skill_flag}"
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)
