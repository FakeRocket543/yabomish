#!/usr/bin/env python3
"""Regression tests for tools/yabomishctl.py + docs/settings-schema.json (issue #52)."""

import copy
import json
import os
import stat
import subprocess
import sys
import tempfile
import time
import unittest
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import yabomishctl as yc  # noqa: E402


class FakeBackend:
    def __init__(self, data=None, fail_times=0):
        self.data = copy.deepcopy(data or {})
        self.fail_times = fail_times
        self.replace_calls = 0

    def read_all(self):
        return copy.deepcopy(self.data)

    def replace_all(self, values):
        self.replace_calls += 1
        if self.fail_times > 0:
            self.fail_times -= 1
            raise yc.BackendError("simulated write failure")
        self.data = copy.deepcopy(values)


class SchemaTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.schema = yc.load_schema()

    def test_schema_has_constraints_and_profiles(self):
        keys = self.schema["keys"]
        self.assertEqual(len(keys), 103)
        self.assertTrue(keys["aiAPIKey"]["sensitive"])
        self.assertFalse(keys["aiAPIKey"]["writable"])
        self.assertTrue(keys["aiCommand"]["risky"])
        self.assertTrue(keys["allowSecureInput"]["risky"])
        self.assertEqual(keys["modeIndicatorStyle"]["allowed"], ["off", "menubar", "floating", "both"])
        self.assertEqual(keys["afmCandidateCount"]["min"], 1)
        self.assertEqual(keys["afmCandidateCount"]["max"], 3)
        self.assertEqual(keys["aiBaseURL"]["default"], "http://127.0.0.1:11434/v1")
        self.assertEqual(keys["wordQuickPattern"]["default"], "HHHH")
        self.assertEqual(keys["wordQuickPattern"]["pattern"], r"^[HT]{4,5}$")
        self.assertEqual(keys["wordQuickPattern3"]["default"], "HHH")
        self.assertEqual(keys["wordQuickPattern3"]["pattern"], r"^[HT]{3,4}$")
        self.assertFalse(keys["wordQuickEnabled"]["default"])
        self.assertTrue(keys["wordQuickUseMoedict"]["default"])
        self.assertTrue(keys["wordQuickUseWiki"]["default"])
        self.assertTrue(keys["wordQuickUseNews"]["default"])
        self.assertEqual(keys["wordQuickWikiThreshold"]["default"], 100)
        self.assertEqual(keys["wordQuickWikiThreshold"]["allowed"], [50, 100, 200])
        self.assertFalse(keys["wordQuickAdvEnabled"]["default"])
        self.assertFalse(keys["proofreadEnabled"]["default"])
        self.assertFalse(keys["wordQuickGeneralDictEnabled"]["default"])
        # #107 local MCP helper prefs
        self.assertFalse(keys["mcpEnabled"]["default"])
        self.assertFalse(keys["mcpEnabled"]["risky"])
        self.assertEqual(keys["mcpPort"]["default"], 8080)
        self.assertEqual(keys["mcpPort"]["min"], 1024)
        self.assertEqual(keys["mcpPort"]["max"], 65535)
        self.assertEqual(keys["mcpVaultPath"]["default"], "")
        self.assertTrue(keys["mcpVaultPath"]["risky"])
        self.assertNotIn("nano", keys["aiCommand"]["variants"])
        self.assertIn("nano", keys["modeIndicatorStyle"]["variants"])
        self.assertFalse(keys["pendingInputMode"]["writable"])
        self.assertTrue(keys["bigramSuggest"]["deprecated"])
        self.assertEqual(len(self.schema["profiles"]), 6)
        for name, profile in self.schema["profiles"].items():
            self.assertIn("keys", profile, name)
            for key, value in profile["keys"].items():
                self.assertIn(key, keys)
                self.assertTrue(keys[key]["writable"], f"{name}:{key}")

    def test_validate_value_rules(self):
        keys = self.schema["keys"]
        bad = [
            ("autoCommit", "true"),  # wrong JSON type
            ("panelPosition", "middle"),
            ("afmCandidateCount", 9),
            ("afmCandidateCount", 1.5),
            ("fixedAlpha", 0.1),
            ("modeIndicatorStyle", "window"),
            ("toastTextColor", "red"),
            ("engTextColor", "bad"),
            ("aiExtra", "{not json"),
            ("aiExtra", "[]"),
            ("translationCustomCommands", "{not json"),
            ("translationCustomCommands", "[]"),
            ("translationCustomCommands", '{"h1":"en"}'),
            ("translationCustomCommands", '{"hk":"h1"}'),
            ("translationCustomCommands", '{"hk":"zh"}'),
            ("translationCustomCommands", '{"hk":"en","HK":"ja"}'),
            ("syncFolder", 123),
            ("wordQuickPattern", "HHHA"),
            ("wordQuickPattern", "thht"),
            ("wordQuickPattern3", "HHHHH"),
            ("wordQuickPattern3", "HHX"),
            ("wordQuickWikiThreshold", 150),
            ("pendingInputMode", "x"),  # internal
            ("bigramSuggest", True),  # deprecated
            ("mcpPort", 1023),
            ("mcpPort", 65536),
            ("mcpPort", "8080"),
            ("mcpEnabled", "true"),
            ("mcpVaultPath", 123),
        ]
        for key, value in bad:
            errs = yc.validate_value(key, value, keys[key])
            self.assertTrue(errs, f"expected error for {key}={value!r}")
        good = [
            ("autoCommit", True),
            ("panelPosition", "fixed"),
            ("afmCandidateCount", 3),
            ("afmPauseSeconds", 0.6),
            ("fixedAlpha", 1.0),
            ("engTextColor", ""),
            ("toastTextColor", "#a1B2c3"),
            ("aiExtra", ""),
            ("aiExtra", '{"reasoning_effort":"low"}'),
            ("translationCustomCommands", ""),
            ("translationCustomCommands", '{"hk":"zh-Hant","ru":"ru"}'),
            ("translationCustomCommands", '{"EN":"ja","twx":"en-GB"}'),
            ("aiBaseURL", "http://127.0.0.1:11434/v1"),
            ("currentContext", "tw"),
            ("currentContext", ""),
            ("modeIndicatorStyle", "both"),
            ("wordQuickPattern", "HHHH"),
            ("wordQuickPattern", "THHT"),
            ("wordQuickPattern", "HHHHT"),
            ("wordQuickPattern", "HHHH"),
            ("wordQuickPattern3", "HHH"),
            ("wordQuickPattern3", "HTH"),
            ("wordQuickPattern3", "HHHT"),
            ("wordQuickWikiThreshold", 50),
            ("wordQuickWikiThreshold", 200),
            ("wordQuickUseMoedict", False),
            ("wordQuickAdvEnabled", True),
            ("proofreadEnabled", True),
            ("wordQuickGeneralDictEnabled", True),
            ("mcpEnabled", True),
            ("mcpPort", 1024),
            ("mcpPort", 8080),
            ("mcpPort", 65535),
            ("mcpVaultPath", ""),
            ("mcpVaultPath", "/Users/example/Vault"),
        ]
        for key, value in good:
            self.assertEqual(yc.validate_value(key, value, keys[key]), [], f"unexpected error for {key}={value!r}")
        self.assertEqual(yc.validate_value("syncFolder", None, keys["syncFolder"]), [])
        too_many = "{" + ",".join(
            f'"a{chr(97 + i // 26)}{chr(97 + i % 26)}":"en"' for i in range(65)
        ) + "}"
        self.assertTrue(yc.validate_value("translationCustomCommands", too_many, keys["translationCustomCommands"]))

    def test_parse_cli_values(self):
        keys = self.schema["keys"]
        self.assertIs(yc.parse_cli_value("autoCommit", "false", keys["autoCommit"]), False)
        self.assertEqual(yc.parse_cli_value("afmCandidateCount", "2", keys["afmCandidateCount"]), 2)
        self.assertAlmostEqual(yc.parse_cli_value("fixedAlpha", "0.85", keys["fixedAlpha"]), 0.85)
        self.assertEqual(yc.parse_cli_value("domainOrder", '["domain_it"]', keys["domainOrder"]), ["domain_it"])
        self.assertIsNone(yc.parse_cli_value("panelPosition", "null", keys["panelPosition"]))
        with self.assertRaises(yc.CLIError):
            yc.parse_cli_value("autoCommit", "maybe", keys["autoCommit"])
        with self.assertRaises(yc.CLIError):
            yc.parse_cli_value("domainOrder", "domain_it", keys["domainOrder"])

    def test_generated_docs_and_schema_are_current(self):
        proc = subprocess.run(
            [sys.executable, str(ROOT / "tools/gen_prefs_table.py"), "--check"],
            capture_output=True, text=True,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr or proc.stdout)

    def test_schema_keys_and_allowed_values_exist_in_sources(self):
        """Catch drift when a key/enum literal is renamed in Swift without updating KEY_META."""
        sources = list((ROOT / "YabomishIM/Sources").rglob("*.swift"))
        sources += list((ROOT / "YabomishPrefs/Sources").rglob("*.swift"))
        text = "\n".join(p.read_text(encoding="utf-8", errors="ignore") for p in sources)
        for key in self.schema["keys"]:
            self.assertTrue(
                f'"{key}"' in text or f"var {key}" in text or f".{key}" in text,
                f"schema key not found in Swift sources: {key}",
            )
        for key, entry in self.schema["keys"].items():
            for value in entry.get("allowed", []):
                needle = f'"{value}"' if isinstance(value, str) else str(value)
                self.assertIn(needle, text, f"allowed value missing from sources: {key}={value}")
            for bound_key in ("min", "max"):
                bound = entry.get(bound_key)
                if bound is None:
                    continue
                forms = {str(bound), str(int(bound)) if float(bound).is_integer() else str(bound)}
                self.assertTrue(
                    any(f in text for f in forms),
                    f"{bound_key} for {key} ({bound}) not found in Swift sources",
                )

    def test_error_reports_all_invalid_assignments(self):
        settings = {
            "panelPosition": "middle",
            "afmCandidateCount": 9,
            "unknownKey": 1,
        }
        normalized, errors = yc.validate_changes(self.schema, settings)
        self.assertEqual(normalized, {})
        self.assertTrue(any("unknown key" in e for e in errors))
        self.assertTrue(any("not one of" in e for e in errors))
        self.assertTrue(any("above maximum" in e for e in errors))


class ApplyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.schema = yc.load_schema()

    def test_dry_run_writes_nothing(self):
        backend = FakeBackend({"autoCommit": False})
        result, rc = yc.apply_changes(
            self.schema, backend, backend.read_all(), {"autoCommit": True, "panelPosition": "fixed"},
            dry_run=True,
        )
        self.assertEqual(rc, 0)
        self.assertTrue(result["ok"])
        self.assertFalse(result["written"])
        self.assertEqual(backend.replace_calls, 0)
        self.assertEqual(backend.data, {"autoCommit": False})
        self.assertEqual({c["key"] for c in result["changes"]}, {"autoCommit", "panelPosition"})

    def test_all_or_nothing_on_validation_error(self):
        backend = FakeBackend({"autoCommit": False})
        result, rc = yc.apply_changes(
            self.schema, backend, backend.read_all(),
            {"autoCommit": True, "afmCandidateCount": 99},
        )
        self.assertEqual(rc, 1)
        self.assertFalse(result["ok"])
        self.assertEqual(backend.replace_calls, 0)
        self.assertEqual(backend.data, {"autoCommit": False})

    def test_rollback_on_write_failure(self):
        backend = FakeBackend({"autoCommit": False}, fail_times=1)
        result, rc = yc.apply_changes(
            self.schema, backend, backend.read_all(), {"autoCommit": True},
        )
        self.assertEqual(rc, 1)
        self.assertFalse(result["ok"])
        self.assertTrue(result["rollback"]["ok"])
        self.assertEqual(backend.data, {"autoCommit": False})
        self.assertGreaterEqual(backend.replace_calls, 2)

    def test_permissions_only_for_effective_changes(self):
        backend = FakeBackend({})
        result, rc = yc.apply_changes(self.schema, backend, {}, {"aiAPIKey": "secret"})
        self.assertEqual(rc, 1)
        self.assertIn("not writable", " ".join(result["errors"]))
        self.assertEqual(backend.data, {})
        result, rc = yc.apply_changes(self.schema, backend, {}, {"aiCommand": "/bin/echo x"})
        self.assertEqual(rc, 1)
        self.assertIn("--allow-risky", " ".join(result["errors"]))
        result, rc = yc.apply_changes(
            self.schema, backend, {}, {"aiCommand": "/bin/echo x"},
            allow_risky=True, no_broadcast=True,
        )
        self.assertEqual(rc, 0)
        self.assertEqual(backend.data["aiCommand"], "/bin/echo x")

    def test_suggest_strategy_clears_saved_layer_order(self):
        backend = FakeBackend({"suggestStrategy": "general", "suggestLayerOrder": ["domain_it"]})
        result, rc = yc.apply_changes(
            self.schema, backend, backend.read_all(), {"suggestStrategy": "domain"}, no_broadcast=True,
        )
        self.assertEqual(rc, 0)
        self.assertNotIn("suggestLayerOrder", backend.data)
        self.assertEqual(backend.data["suggestStrategy"], "domain")
        ops = {c["key"]: c["operation"] for c in result["changes"]}
        self.assertEqual(ops.get("suggestLayerOrder"), "delete")

    def test_nano_variant_rejects_unavailable_keys(self):
        backend = FakeBackend({})
        result, rc = yc.apply_changes(
            self.schema, backend, {}, {"afmSuggest": True}, suite="nano",
        )
        self.assertEqual(rc, 1)
        self.assertIn("not available in nano", " ".join(result["errors"]))
        self.assertEqual(backend.data, {})

    def test_delete_and_default_skip(self):
        backend = FakeBackend({"autoCommit": True})
        result, rc = yc.apply_changes(self.schema, backend, backend.read_all(), {"autoCommit": None})
        self.assertEqual(rc, 0)
        self.assertEqual(result["changes"][0]["operation"], "delete")
        self.assertNotIn("autoCommit", backend.data)

    def test_dependency_warnings(self):
        warnings = yc.dependency_warnings(
            self.schema, {"afmSuggest": False}, {"afmCandidateCount": 3}
        )
        self.assertTrue(any("afmSuggest" in w for w in warnings))
        warnings = yc.dependency_warnings(
            self.schema, {"afmSuggest": False}, {"afmSuggest": False}
        )
        self.assertEqual(warnings, [])


class CLISmokeTests(unittest.TestCase):
    """End-to-end CLI tests against an isolated throwaway UserDefaults domain."""

    def setUp(self):
        self.domain = f"com.yabomishctl.selftest.{uuid.uuid4().hex[:12]}"
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._cleanup)

    def _cleanup(self):
        subprocess.run(["/usr/bin/defaults", "delete", self.domain], capture_output=True)
        self.tmp.cleanup()

    def run_cli(self, *args, input_text=None, expect=0):
        cmd = [sys.executable, str(ROOT / "tools/yabomishctl.py"), *args]
        proc = subprocess.run(cmd, capture_output=True, text=True, input=input_text)
        self.assertEqual(proc.returncode, expect, f"{cmd}: rc={proc.returncode}\nstdout={proc.stdout}\nstderr={proc.stderr}")
        return proc

    def run_json(self, *args, **kwargs):
        proc = self.run_cli(*args, **kwargs)
        return json.loads(proc.stdout)

    def test_schema_and_profiles_via_cli(self):
        data = self.run_json("schema", "--json")
        self.assertTrue(data["ok"])
        self.assertIn("profiles", data["schema"])
        prof = self.run_json("profile", "show", "speed-typing", "--json")
        self.assertEqual(prof["id"], "speed-typing")
        self.assertIn("keys", prof)

    def test_set_get_dryrun_and_delete(self):
        d = self.domain
        dry = self.run_json("set", "panelPosition", "fixed", "--domain", d, "--dry-run", "--json")
        self.assertTrue(dry["dry_run"])
        self.assertFalse(dry["written"])
        got = self.run_json("get", "panelPosition", "--domain", d, "--json")
        self.assertFalse(got["keys"]["panelPosition"]["present"])
        self.assertEqual(got["keys"]["panelPosition"]["value"], "cursor")

        res = self.run_json("set", "panelPosition", "fixed", "--domain", d, "--no-broadcast", "--json")
        self.assertTrue(res["written"])
        got = self.run_json("get", "panelPosition", "--domain", d, "--json")
        self.assertTrue(got["keys"]["panelPosition"]["present"])
        self.assertEqual(got["keys"]["panelPosition"]["value"], "fixed")

        res = self.run_json("set", "panelPosition", "null", "--domain", d, "--no-broadcast", "--json")
        self.assertEqual(res["changes"][0]["operation"], "delete")
        got = self.run_json("get", "panelPosition", "--domain", d, "--json")
        self.assertFalse(got["keys"]["panelPosition"]["present"])

    def test_apply_atomic_and_profile_apply(self):
        settings = {"panelPosition": "fixed", "fixedAlignment": "left", "afmCandidateCount": 2}
        path = Path(self.tmp.name) / "settings.json"
        path.write_text(json.dumps(settings), encoding="utf-8")
        res = self.run_json("apply", "--from", str(path), "--domain", self.domain, "--no-broadcast", "--json")
        self.assertTrue(res["written"])
        self.assertEqual({c["key"] for c in res["changes"]}, set(settings))

        # invalid batch leaves existing settings untouched
        bad = Path(self.tmp.name) / "bad.json"
        bad.write_text(json.dumps({"panelPosition": "cursor", "fixedAlpha": 0.1}), encoding="utf-8")
        proc = self.run_cli("apply", "--from", str(bad), "--domain", self.domain, "--no-broadcast", "--json", expect=1)
        self.assertFalse(json.loads(proc.stdout)["ok"])
        got = self.run_json("get", "panelPosition", "--domain", self.domain, "--json")
        self.assertEqual(got["keys"]["panelPosition"]["value"], "fixed")

        dry = self.run_json("profile", "apply", "low-distraction", "--domain", self.domain, "--dry-run", "--json")
        self.assertTrue(dry["ok"])
        self.assertTrue(dry["dry_run"])
        self.assertEqual(dry["warnings"], [])
        applied = self.run_json("profile", "apply", "low-distraction", "--domain", self.domain, "--no-broadcast", "--json")
        self.assertTrue(applied["written"])
        got = self.run_json("get", "showActivateToast", "suggestEnabled", "--domain", self.domain, "--json")
        self.assertIs(got["keys"]["showActivateToast"]["value"], False)
        self.assertIs(got["keys"]["suggestEnabled"]["value"], False)

    def test_sensitive_redaction_and_backup_restore(self):
        d = self.domain
        secret = "sk-selftest-secret-value"
        proc = self.run_cli("set", "aiAPIKey", secret, "--domain", d, "--no-broadcast", "--json", expect=1)
        self.assertIn("not writable", proc.stdout)
        # simulate a legacy plist entry (new writes are Keychain/GUI-only)
        backend = yc.DefaultsBackend(d)
        backend.replace_all({"aiAPIKey": secret})
        got = self.run_json("get", "aiAPIKey", "--domain", d, "--json")
        self.assertEqual(got["keys"]["aiAPIKey"]["value"], "[REDACTED]")
        self.assertFalse(got["keys"]["aiAPIKey"]["writable"])
        self.assertNotIn(secret, json.dumps(got))

        self.run_json("set", "panelPosition", "fixed", "--domain", d, "--no-broadcast", "--json")
        self.run_json("set", "autoCommit", "true", "--domain", d, "--no-broadcast", "--json")
        backup_path = Path(self.tmp.name) / "backup.json"
        res = self.run_json("backup", "--domain", d, "--out", str(backup_path), "--json")
        self.assertTrue(res["ok"])
        self.assertEqual(stat.S_IMODE(os.stat(backup_path).st_mode), 0o600)
        backup_text = backup_path.read_text(encoding="utf-8")
        self.assertNotIn(secret, backup_text)
        backup = json.loads(backup_text)
        self.assertNotIn("aiAPIKey", backup["present"])
        self.assertEqual(backup["present"]["panelPosition"], "fixed")

        # mutate after backup: change a key and add a new one
        self.run_json("set", "panelPosition", "cursor", "--domain", d, "--no-broadcast", "--json")
        self.run_json("set", "fixedAlignment", "right", "--domain", d, "--no-broadcast", "--json")
        dry = self.run_json("restore", str(backup_path), "--domain", d, "--dry-run", "--json")
        self.assertTrue(dry["dry_run"])
        self.assertEqual({c["key"] for c in dry["changes"]}, {"panelPosition", "fixedAlignment"})
        restored = self.run_json("restore", str(backup_path), "--domain", d, "--no-broadcast", "--json")
        self.assertTrue(restored["written"])
        got = self.run_json("get", "panelPosition", "fixedAlignment", "autoCommit", "--domain", d, "--json")
        self.assertEqual(got["keys"]["panelPosition"]["value"], "fixed")
        self.assertFalse(got["keys"]["fixedAlignment"]["present"])
        self.assertTrue(got["keys"]["autoCommit"]["value"])
        # sensitive key was neither exported nor removed by restore
        got_secret = self.run_json("get", "aiAPIKey", "--domain", d, "--json")
        self.assertTrue(got_secret["keys"]["aiAPIKey"]["present"])

    def test_backup_restore_dynamic_keys_and_suite_mismatch(self):
        d = self.domain
        backend = yc.DefaultsBackend(d)
        backend.replace_all({
            "panelPosition": "fixed",
            "domain_it": True,
            "domain_it_pri": 5,
            "globalEnglishMode": True,
            "appModeMemory": {"com.example.app": True},
        })
        backup_path = Path(self.tmp.name) / "dynamic-backup.json"
        # pre-existing 0644 file must be replaced with 0600 on backup
        backup_path.write_text("old", encoding="utf-8")
        os.chmod(backup_path, 0o644)
        res = self.run_json("backup", "--domain", d, "--out", str(backup_path), "--json")
        self.assertEqual(stat.S_IMODE(os.stat(backup_path).st_mode), 0o600)
        self.assertTrue(res["ok"])
        backup = json.loads(backup_path.read_text(encoding="utf-8"))
        self.assertEqual(backup["present"]["domain_it"], True)
        self.assertTrue(backup["present"]["globalEnglishMode"])

        raw = backend.read_all()
        raw["domain_it"] = False
        raw.pop("globalEnglishMode", None)
        raw["fixedAlignment"] = "left"
        backend.replace_all(raw)
        # wrong suite must be refused
        proc = self.run_cli("restore", str(backup_path), "--suite", "dev", "--domain", d, "--json", expect=1)
        self.assertIn("backup target mismatch", proc.stdout)
        restored = self.run_json("restore", str(backup_path), "--domain", d, "--no-broadcast", "--json")
        self.assertTrue(restored["ok"])
        after = backend.read_all()
        self.assertEqual(after.get("domain_it"), True)
        self.assertEqual(after.get("domain_it_pri"), 5)
        self.assertEqual(after.get("globalEnglishMode"), True)
        self.assertEqual(after.get("appModeMemory"), {"com.example.app": True})
        self.assertNotIn("fixedAlignment", after)

    def test_validate_command_reports_all_errors(self):
        proc = self.run_cli(
            "validate", "panelPosition=middle", "afmCandidateCount=9", "bogusKey=1", "--json", expect=1
        )
        data = json.loads(proc.stdout)
        self.assertFalse(data["ok"])
        self.assertGreaterEqual(len(data["errors"]), 3)

    def test_unknown_suite_rejected(self):
        proc = self.run_cli("get", "autoCommit", "--suite", "bogus", "--json", expect=2)
        self.assertNotEqual(proc.returncode, 0)

    def test_broadcast_actually_delivers(self):
        """CLI must actually post com.yabomish.prefsChanged (JXA null args silently don't deliver)."""
        observer_src = Path(self.tmp.name) / "observer.swift"
        observer_bin = Path(self.tmp.name) / "observer"
        observer_src.write_text(
            "import Foundation\n"
            "let center = DistributedNotificationCenter.default()\n"
            "center.addObserver(forName: Notification.Name(\"com.yabomish.prefsChanged\"), object: nil, queue: .main) { _ in\n"
            "    print(\"RECEIVED\"); exit(0)\n"
            "}\n"
            "DispatchQueue.main.asyncAfter(deadline: .now() + 8) { print(\"TIMEOUT\"); exit(2) }\n"
            "RunLoop.main.run()\n",
            encoding="utf-8",
        )
        build = subprocess.run(
            ["/usr/bin/xcrun", "swiftc", "-O", str(observer_src), "-o", str(observer_bin)],
            capture_output=True, text=True,
        )
        if build.returncode != 0:
            self.skipTest(f"swiftc unavailable: {build.stderr[-200:]}")
        observer = subprocess.Popen([str(observer_bin)], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        try:
            time.sleep(0.4)
            res = self.run_json("set", "autoCommit", "true", "--domain", self.domain, "--json")
            self.assertTrue(res["broadcasted"], res)
            out, _ = observer.communicate(timeout=6)
            self.assertEqual(observer.returncode, 0, out)
            self.assertIn("RECEIVED", out)
        finally:
            if observer.poll() is None:
                observer.kill()
            observer.wait(timeout=2)


if __name__ == "__main__":
    unittest.main(verbosity=2)
