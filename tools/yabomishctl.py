#!/usr/bin/env python3
"""yabomishctl — safe local settings CLI for Yabomish (issue #52).

Reads the generated schema (`docs/settings-schema.json`, built by
`tools/gen_prefs_table.py`) and manipulates the UserDefaults suites used by the
input method / prefs app. No network, no daemon, no execution of aiCommand or
commands.json entries.

Examples:
    tools/yabomishctl.py schema --json
    tools/yabomishctl.py get --suite dev --json
    tools/yabomishctl.py get modeIndicatorStyle --suite stable
    tools/yabomishctl.py validate panelPosition=fixed fixedAlignment=center
    tools/yabomishctl.py set panelPosition fixed --dry-run
    tools/yabomishctl.py apply --from settings.json --dry-run
    tools/yabomishctl.py profile list
    tools/yabomishctl.py profile show speed-typing
    tools/yabomishctl.py profile apply speed-typing --suite dev
    tools/yabomishctl.py backup --out before.json
    tools/yabomishctl.py restore before.json --dry-run

Safety:
- every key/type/enum/range/format is validated against the schema before any write;
- writes update the whole suite plist (import + exact stale-key deletion) with rollback on failure;
  a prefsChanged broadcast is posted after a successful non-dry-run write;
- sensitive keys (aiAPIKey) are read-only here (managed by the prefs app via Keychain):
  redacted on read, never exported in backups or profiles, and not writable by the CLI;
- risky keys (aiCommand, aiBaseURL, syncFolder, currentContext, allowSecureInput)
  need --allow-risky to write;
- `--dry-run` never writes or broadcasts.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import plistlib
import re
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCHEMA_PATH = ROOT / "docs/settings-schema.json"
DEFAULTS_BIN = "/usr/bin/defaults"
JSON_DEFAULT_SUITE = "stable"
MISSING = object()


class CLIError(Exception):
    pass


class BackendError(CLIError):
    pass


class DefaultsBackend:
    """UserDefaults domain backend via /usr/bin/defaults export/import."""

    def __init__(self, domain: str):
        self.domain = domain

    def read_all(self) -> dict:
        proc = subprocess.run(
            [DEFAULTS_BIN, "export", self.domain, "-"],
            capture_output=True,
        )
        if proc.returncode != 0:
            msg = proc.stderr.decode("utf-8", "replace").strip()
            if "does not exist" in msg or "not found" in msg.lower() or not msg:
                return {}
            raise BackendError(f"defaults export {self.domain}: {msg}")
        if not proc.stdout.strip():
            return {}
        try:
            data = plistlib.loads(proc.stdout)
        except Exception as exc:  # corrupt / unexpected output
            raise BackendError(f"defaults export {self.domain}: unable to parse plist: {exc}") from exc
        if not isinstance(data, dict):
            raise BackendError(f"defaults export {self.domain}: expected dictionary")
        return dict(data)

    def replace_all(self, values: dict) -> None:
        # `defaults import` merges keys; it does not remove keys absent from the
        # imported plist. Delete stale keys explicitly so restore/delete are exact.
        current = self.read_all()
        try:
            payload = plistlib.dumps(values, fmt=plistlib.FMT_XML, sort_keys=True)
        except Exception as exc:
            raise BackendError(f"unable to encode preferences plist: {exc}") from exc
        proc = subprocess.run(
            [DEFAULTS_BIN, "import", self.domain, "-"],
            input=payload,
            capture_output=True,
        )
        if proc.returncode != 0:
            msg = proc.stderr.decode("utf-8", "replace").strip()
            raise BackendError(f"defaults import {self.domain}: {msg or 'failed'}")
        for key in sorted(set(current) - set(values)):
            dproc = subprocess.run(
                [DEFAULTS_BIN, "delete", self.domain, key],
                capture_output=True,
            )
            if dproc.returncode != 0:
                msg = dproc.stderr.decode("utf-8", "replace").strip()
                low = msg.lower()
                missing = ("not found" in low or "does not exist" in low
                           or "could not find key" in low or "does not contain" in low)
                if not missing:
                    raise BackendError(f"defaults delete {self.domain} {key}: {msg or 'failed'}")


def load_schema(path: Path = SCHEMA_PATH) -> dict:
    try:
        schema = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError as exc:
        raise CLIError(f"schema not found: {path} (run tools/gen_prefs_table.py)") from exc
    except json.JSONDecodeError as exc:
        raise CLIError(f"invalid schema {path}: {exc}") from exc
    if not isinstance(schema.get("keys"), dict):
        raise CLIError(f"invalid schema: missing keys in {path}")
    return schema


def suite_info(schema: dict, suite: str, domain_override: str | None = None) -> tuple[str, str]:
    suites = schema.get("suites", {})
    if domain_override:
        return suite, domain_override
    if suite not in suites:
        raise CLIError(f"unknown suite '{suite}' (choose: {', '.join(sorted(suites))})")
    return suite, suites[suite]["domain"]


def is_dynamic_key(schema: dict, key: str) -> bool:
    if key in schema.get("dynamic_keys", []):
        return True
    return any(key.startswith(prefix) for prefix in schema.get("dynamic_prefixes", {}))


def keychain_present(schema: dict, suite: str, domain: str, raw: dict) -> bool:
    """For read-only sensitive display: detect a Keychain item without exposing it."""
    if "aiAPIKey" in raw:
        return True
    expected = schema.get("suites", {}).get(suite, {}).get("domain")
    if domain != expected:
        return False
    dir_name = {"stable": "Yabomish", "dev": "YabomishDev", "nano": "YabomishNano"}.get(suite, "Yabomish")
    service = f"com.yabomish.aikey.{dir_name}"
    try:
        proc = subprocess.run(
            ["/usr/bin/security", "find-generic-password", "-s", service, "-a", "default"],
            capture_output=True,
        )
    except OSError:
        return False
    return proc.returncode == 0


def redact(key: str, entry: dict, value):
    if entry.get("sensitive"):
        return "[REDACTED]"
    return value


def is_number(value) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def parse_cli_value(key: str, raw: str, entry: dict):
    """Parse a CLI string into the schema type. `null` means unset/delete."""
    if raw == "null":
        return None
    typ = entry.get("type")
    if typ == "bool":
        low = raw.lower()
        if low in ("true", "1", "yes", "on"):
            return True
        if low in ("false", "0", "no", "off"):
            return False
        raise CLIError(f"{key}: invalid bool '{raw}' (use true/false)")
    if typ == "int":
        if not re.fullmatch(r"[+-]?\d+", raw.strip()):
            raise CLIError(f"{key}: invalid int '{raw}'")
        return int(raw.strip())
    if typ == "double":
        try:
            value = float(raw)
        except ValueError as exc:
            raise CLIError(f"{key}: invalid number '{raw}'") from exc
        if not math.isfinite(value):
            raise CLIError(f"{key}: number must be finite")
        return value
    if typ == "string_array":
        try:
            value = json.loads(raw)
        except json.JSONDecodeError as exc:
            raise CLIError(f"{key}: invalid JSON array '{raw}'") from exc
        if not isinstance(value, list) or not all(isinstance(x, str) for x in value):
            raise CLIError(f"{key}: expected a JSON array of strings, got {raw}")
        return value
    if typ == "string":
        return raw
    raise CLIError(f"{key}: unsupported schema type {typ!r}")


_CUSTOM_ALIAS_RE = re.compile(r"^[A-Za-z]{1,16}$")
_CUSTOM_MAX = 64
_ZH_ALIASES = {
    "zh-tw", "zh_tw", "zh-hant-tw",
    "zh-hk", "zh_hk", "zh-hant-hk",
    "zh-mo", "zh_mo", "zh-hant-mo",
    "zh-hant",
    "zh-cn", "zh_cn", "zh-hans-cn",
    "zh-sg", "zh_sg", "zh-hans-sg",
    "zh-hans",
}


def valid_language_tag(raw: str) -> bool:
    t = raw.strip()
    if not t:
        return False
    low = t.lower()
    if low == "zh":
        return False
    if low in _ZH_ALIASES:
        return True
    parts = t.split("-")
    if not (1 <= len(parts) <= 8) or len(t) > 35:
        return False
    if not re.fullmatch(r"[A-Za-z]{2,8}", parts[0]):
        return False
    return all(re.fullmatch(r"[A-Za-z0-9]{2,8}", part) for part in parts[1:])


def validate_translation_custom_commands(raw: str) -> list[str]:
    errors: list[str] = []
    try:
        parsed = json.loads(raw)
    except json.JSONDecodeError as exc:
        return [f"invalid JSON: {exc}"]
    if not isinstance(parsed, dict):
        return ["expected JSON object mapping alias to language tag"]
    if len(parsed) > _CUSTOM_MAX:
        errors.append(f"at most {_CUSTOM_MAX} custom commands")
    seen: set[str] = set()
    for alias, target in parsed.items():
        if not isinstance(alias, str) or not _CUSTOM_ALIAS_RE.fullmatch(alias):
            errors.append(f"alias {alias!r} must be 1-16 ASCII letters")
            continue
        low = alias.lower()
        if low in seen:
            errors.append(f"duplicate alias {low!r}")
            continue
        seen.add(low)
        if not isinstance(target, str) or not valid_language_tag(target):
            errors.append(f"target for {alias!r} is not a valid language tag")
    return errors


def validate_value(key: str, value, entry: dict) -> list[str]:
    """Validate a native JSON value against one schema entry. None = unset."""
    errors: list[str] = []
    if not entry.get("writable", True) or entry.get("internal") or entry.get("deprecated"):
        return [f"{key}: key is not writable (internal/deprecated/read-only)"]
    if value is None:
        return errors
    typ = entry.get("type")
    if typ == "bool":
        if not isinstance(value, bool):
            errors.append(f"{key}: expected bool, got {type(value).__name__}")
            return errors
    elif typ == "int":
        if not isinstance(value, int) or isinstance(value, bool):
            errors.append(f"{key}: expected int, got {type(value).__name__}")
            return errors
    elif typ == "double":
        if not is_number(value):
            errors.append(f"{key}: expected number, got {type(value).__name__}")
            return errors
        value = float(value)
        if not math.isfinite(value):
            errors.append(f"{key}: number must be finite")
            return errors
    elif typ == "string":
        if not isinstance(value, str):
            errors.append(f"{key}: expected string, got {type(value).__name__}")
            return errors
    elif typ == "string_array":
        if not isinstance(value, list) or not all(isinstance(x, str) for x in value):
            errors.append(f"{key}: expected array of strings")
            return errors
    else:
        errors.append(f"{key}: unsupported schema type {typ!r}")
        return errors

    allowed = entry.get("allowed")
    if allowed is not None and value not in allowed:
        errors.append(f"{key}: '{value}' is not one of {'/'.join(map(str, allowed))}")
    if is_number(value):
        lo = entry.get("min")
        hi = entry.get("max")
        if lo is not None and value < lo:
            errors.append(f"{key}: {value} below minimum {lo}")
        if hi is not None and value > hi:
            errors.append(f"{key}: {value} above maximum {hi}")
    if isinstance(value, str):
        optional_empty = entry.get("optional_empty") or entry.get("optional")
        if value == "" and optional_empty:
            pass
        else:
            pattern = entry.get("pattern")
            if pattern and not re.search(pattern, value):
                errors.append(f"{key}: '{value}' does not match {pattern}")
            if entry.get("format") == "hex_color":
                if not re.fullmatch(r"#[0-9A-Fa-f]{6}", value):
                    errors.append(f"{key}: expected #RRGGBB color, got '{value}'")
        if entry.get("validate") == "translation_custom_commands" and value != "":
            for msg in validate_translation_custom_commands(value):
                errors.append(f"{key}: {msg}")
        elif entry.get("validate") == "json_object" and value != "":
            try:
                parsed = json.loads(value)
            except json.JSONDecodeError as exc:
                errors.append(f"{key}: invalid JSON: {exc}")
            else:
                if not isinstance(parsed, dict):
                    errors.append(f"{key}: expected JSON object string")
    return errors


def validate_changes(schema: dict, changes: dict, suite: str | None = None) -> tuple[dict, list[str]]:
    """Return (normalized_changes, errors). None means delete/unset.
    Permission checks are done on effective diff keys in apply_changes()."""
    errors: list[str] = []
    normalized: dict = {}
    keys = schema["keys"]
    for key, value in changes.items():
        entry = keys.get(key)
        if entry is None:
            if is_dynamic_key(schema, key):
                if value is not None and not isinstance(value, (bool, int, float, str, list, dict)):
                    errors.append(f"{key}: unsupported dynamic value type {type(value).__name__}")
                    continue
                normalized[key] = value
                continue
            errors.append(f"unknown key: {key}")
            continue
        if suite and suite not in entry.get("variants", ["stable", "dev", "nano"]):
            allowed = "/".join(entry.get("variants", []))
            errors.append(f"{key}: not available in {suite} suite (variants: {allowed})")
            continue
        errs = validate_value(key, value, entry)
        if errs:
            errors.extend(errs)
            continue
        # normalize numeric values to schema type for clean diffs/plists
        if value is not None and entry.get("type") == "double":
            value = float(value)
        if value is not None and entry.get("type") == "int":
            value = int(value)
        normalized[key] = value
    return normalized, errors


def permission_errors(schema: dict, keys, allow_risky: bool) -> list[str]:
    errors: list[str] = []
    for key in sorted(set(keys)):
        entry = schema["keys"].get(key, {})
        if entry.get("risky") and not allow_risky:
            errors.append(f"{key}: risky key requires --allow-risky")
    return errors


def dependency_warnings(schema: dict, raw: dict, changes: dict) -> list[str]:
    def effective(key):
        if key in changes:
            return None if changes[key] is None else changes[key]
        if key in raw:
            return raw[key]
        entry = schema["keys"].get(key)
        return entry.get("default") if entry else None

    warnings: list[str] = []
    for key, value in changes.items():
        if value is None:
            continue
        entry = schema["keys"].get(key, {})
        # 設回預設值不需要依賴警告（例如低干擾模板關閉所有聯想）
        if value == entry.get("default") and type(value) is type(entry.get("default")):
            continue
        for dep in entry.get("depends_on", []):
            dep_key = dep["key"]
            dep_val = effective(dep_key)
            ok = True
            if "equals" in dep:
                ok = dep_val == dep["equals"]
                want = f"{dep_key}={dep['equals']}"
            elif "in" in dep:
                ok = dep_val in dep["in"]
                want = f"{dep_key} in {'/'.join(map(str, dep['in']))}"
            else:
                want = dep_key
            if not ok:
                warnings.append(
                    f"{key}: depends on {want} (current effective {dep_key}={dep_val!r}); "
                    "value will be stored but may not take effect"
                )
    return warnings


def with_changes(raw: dict, changes: dict) -> dict:
    updated = dict(raw)
    for key, value in changes.items():
        if value is None:
            updated.pop(key, None)
        else:
            updated[key] = value
    return updated


def compute_diff(schema: dict, raw: dict, changes: dict) -> list[dict]:
    """Describe only effective changes against the current raw domain."""
    diff = []
    for key in sorted(changes):
        value = changes[key]
        entry = schema["keys"].get(key, {})
        present = key in raw
        old = raw.get(key, MISSING)
        if value is None:
            if not present:
                continue
            diff.append({
                "key": key,
                "operation": "delete",
                "from": redact(key, entry, old),
                "from_present": True,
                "to": None,
            })
            continue
        if present:
            same_type = type(old) is type(value) or (is_number(old) and is_number(value))
            if same_type and old == value:
                continue
        diff.append({
            "key": key,
            "operation": "set",
            "from": redact(key, entry, old) if present else None,
            "from_present": present,
            "to": redact(key, entry, value),
        })
    return diff


def broadcast_changed(name: str) -> bool:
    if os.environ.get("YABOMISHCTL_NO_BROADCAST") == "1":
        return False
    script = (
        'ObjC.import("Foundation"); '
        '$.NSDistributedNotificationCenter.defaultCenter'
        f'.postNotificationNameObjectUserInfo("{name}", $(), $());'
    )
    try:
        proc = subprocess.run(
            ["/usr/bin/osascript", "-l", "JavaScript", "-e", script],
            capture_output=True,
        )
    except OSError:
        return False
    return proc.returncode == 0


def apply_changes(
    schema: dict,
    backend,
    raw: dict,
    changes: dict,
    *,
    suite: str | None = None,
    dry_run: bool = False,
    no_broadcast: bool = False,
    allow_risky: bool = False,
) -> tuple[dict, int]:
    normalized, errors = validate_changes(schema, changes, suite=suite)
    if errors:
        return {"ok": False, "errors": errors, "warnings": []}, 1
    # Mirror Prefs/PrefsStore side effect: changing suggestStrategy invalidates saved layer order.
    if "suggestStrategy" in normalized and normalized["suggestStrategy"] is not None:
        current_strategy = raw.get("suggestStrategy", schema["keys"]["suggestStrategy"].get("default"))
        if current_strategy != normalized["suggestStrategy"] and "suggestLayerOrder" not in normalized:
            normalized["suggestLayerOrder"] = None

    diff = compute_diff(schema, raw, normalized)
    perm_errors = permission_errors(schema, [item["key"] for item in diff], allow_risky)
    warnings = dependency_warnings(schema, raw, normalized) if normalized else []
    if perm_errors:
        return {"ok": False, "errors": perm_errors, "warnings": warnings}, 1
    result = {
        "ok": True,
        "dry_run": bool(dry_run),
        "changes": diff,
        "warnings": warnings,
    }
    if dry_run or not diff:
        result["written"] = False
        result["broadcasted"] = False
        return result, 0

    original = dict(raw)
    updated = with_changes(raw, normalized)
    try:
        backend.replace_all(updated)
    except BaseException as exc:
        rollback_ok = False
        rollback_error = None
        try:
            backend.replace_all(original)
            rollback_ok = True
        except BaseException as rollback_exc:  # pragma: no cover - defensive
            rollback_error = str(rollback_exc)
        result.update({
            "ok": False,
            "errors": [f"write failed: {exc}"],
            "rollback": {"attempted": True, "ok": rollback_ok, "error": rollback_error},
        })
        return result, 1

    result["written"] = True
    broadcasted = False
    if not no_broadcast:
        broadcasted = broadcast_changed(schema.get("broadcast", "com.yabomish.prefsChanged"))
    result["broadcasted"] = broadcasted
    return result, 0


# --- command implementations -------------------------------------------------


def emit(result: dict, as_json: bool, human_lines: list[str] | None = None) -> int:
    if as_json:
        print(json.dumps(result, ensure_ascii=False, indent=2, default=str))
    else:
        lines = human_lines if human_lines is not None else []
        if result.get("ok", True):
            for line in lines:
                print(line)
        else:
            for err in result.get("errors", []):
                print(f"error: {err}", file=sys.stderr)
            for line in lines:
                print(line)
        for warn in result.get("warnings", []):
            print(f"warning: {warn}", file=sys.stderr)
    return 0 if result.get("ok", True) else 1


def format_diff(diff: list[dict]) -> list[str]:
    lines = []
    for item in diff:
        if item["operation"] == "delete":
            lines.append(f"- {item['key']}: {item['from']!r} → (unset)")
        elif item["from_present"]:
            lines.append(f"~ {item['key']}: {item['from']!r} → {item['to']!r}")
        else:
            lines.append(f"+ {item['key']}: (unset) → {item['to']!r}")
    if not lines:
        lines.append("no changes")
    return lines


def cmd_schema(args) -> int:
    schema = load_schema()
    result = {"ok": True, "schema": schema}
    human = [
        f"{len(schema['keys'])} keys; suites: " + ", ".join(schema.get("suites", {}).keys()),
        "use --json for the full machine-readable schema",
    ]
    return emit(result, args.json, human)


def cmd_get(args) -> int:
    schema = load_schema()
    suite, domain = suite_info(schema, args.suite, args.domain)
    backend = DefaultsBackend(domain)
    try:
        raw = backend.read_all()
    except CLIError as exc:
        return emit({"ok": False, "errors": [str(exc)], "suite": suite, "domain": domain}, args.json)
    keys = args.keys or sorted(schema["keys"])
    out = {"ok": True, "suite": suite, "domain": domain, "keys": {}}
    errors: list[str] = []
    human: list[str] = []
    for key in keys:
        entry = schema["keys"].get(key)
        if entry is None:
            errors.append(f"unknown key: {key}")
            continue
        present = key in raw
        source = "explicit" if present else "default"
        if entry.get("sensitive") and keychain_present(schema, suite, domain, raw):
            present = True
            if key not in raw:
                source = "keychain"
        value = raw[key] if key in raw else entry.get("default")
        redacted = redact(key, entry, value)
        out["keys"][key] = {
            "type": entry.get("type"),
            "value": redacted,
            "present": present,
            "source": source,
            "sensitive": bool(entry.get("sensitive")),
            "writable": bool(entry.get("writable", True)),
            "variants": entry.get("variants", []),
        }
        if entry.get("sensitive"):
            human.append(f"{key} = [REDACTED] (present={str(present).lower()})")
        else:
            human.append(f"{key} = {json.dumps(redacted, ensure_ascii=False) if not isinstance(redacted, str) else redacted}")
    if errors:
        out["ok"] = False
        out["errors"] = errors
    return emit(out, args.json, human)


def load_json_file(path: str) -> dict:
    try:
        text = sys.stdin.read() if path == "-" else Path(path).read_text(encoding="utf-8")
        obj = json.loads(text)
    except FileNotFoundError as exc:
        raise CLIError(f"file not found: {path}") from exc
    except json.JSONDecodeError as exc:
        raise CLIError(f"invalid JSON in {path}: {exc}") from exc
    if not isinstance(obj, dict):
        raise CLIError(f"{path}: expected a JSON object of settings")
    return obj


def cmd_validate(args) -> int:
    schema = load_schema()
    suite, domain = suite_info(schema, args.suite, args.domain)
    try:
        if args.from_file:
            if args.pairs:
                raise CLIError("use either --from or key=value assignments, not both")
            changes = load_json_file(args.from_file)
            errors = []
        elif args.pairs:
            changes = {}
            errors = []
            for pair in args.pairs:
                if "=" not in pair:
                    errors.append(f"expected key=value, got '{pair}'")
                    continue
                key, raw_value = pair.split("=", 1)
                entry = schema["keys"].get(key)
                if entry is None:
                    errors.append(f"unknown key: {key}")
                    continue
                try:
                    changes[key] = parse_cli_value(key, raw_value, entry)
                except CLIError as exc:
                    errors.append(str(exc))
        else:
            raise CLIError("provide key=value assignments or --from FILE")
        backend = DefaultsBackend(domain)
        raw = backend.read_all()
    except CLIError as exc:
        return emit({"ok": False, "errors": [str(exc)], "suite": suite, "domain": domain}, args.json)
    normalized, value_errors = validate_changes(schema, changes, suite=suite)
    errors = list(errors) + value_errors
    diff = compute_diff(schema, raw, normalized) if not errors else []
    errors += permission_errors(schema, [item["key"] for item in diff], args.allow_risky)
    warnings = dependency_warnings(schema, raw, normalized) if normalized else []
    result = {"ok": not errors, "suite": suite, "domain": domain, "errors": errors, "warnings": warnings,
              "would_write": [item["key"] for item in diff]}
    human = [f"valid: {', '.join(sorted(normalized.keys()))}" if not errors else ""]
    # human output for errors handled by emit; avoid blank line
    return emit(result, args.json, [h for h in human if h])


def cmd_set(args) -> int:
    schema = load_schema()
    suite, domain = suite_info(schema, args.suite, args.domain)
    try:
        entry = schema["keys"].get(args.key)
        if entry is None:
            raise CLIError(f"unknown key: {args.key}")
        value = parse_cli_value(args.key, args.value, entry)
        backend = DefaultsBackend(domain)
        raw = backend.read_all()
    except CLIError as exc:
        return emit({"ok": False, "errors": [str(exc)], "suite": suite, "domain": domain}, args.json)
    result, rc = apply_changes(
        schema, backend, raw, {args.key: value},
        suite=suite, dry_run=args.dry_run, no_broadcast=args.no_broadcast,
        allow_risky=args.allow_risky,
    )
    result.update({"suite": suite, "domain": domain})
    human = format_diff(result.get("changes", []))
    if result.get("dry_run"):
        human.insert(0, "(dry-run; nothing written)")
    return emit(result, args.json, human)


def cmd_apply(args) -> int:
    schema = load_schema()
    suite, domain = suite_info(schema, args.suite, args.domain)
    try:
        changes = load_json_file(args.from_file)
        backend = DefaultsBackend(domain)
        raw = backend.read_all()
    except CLIError as exc:
        return emit({"ok": False, "errors": [str(exc)], "suite": suite, "domain": domain}, args.json)
    result, rc = apply_changes(
        schema, backend, raw, changes,
        suite=suite, dry_run=args.dry_run, no_broadcast=args.no_broadcast,
        allow_risky=args.allow_risky,
    )
    result.update({"suite": suite, "domain": domain})
    human = format_diff(result.get("changes", []))
    if result.get("dry_run"):
        human.insert(0, "(dry-run; nothing written)")
    return emit(result, args.json, human)


def cmd_profile(args) -> int:
    schema = load_schema()
    profiles = schema.get("profiles", {})
    if args.action == "list":
        result = {"ok": True, "profiles": [
            {"id": name, "name": p.get("name"), "description": p.get("description"),
             "keys": sorted(p.get("keys", {}))}
            for name, p in profiles.items()
        ]}
        human = [f"{p['id']}: {p['name']} — {p['description']}" for p in result["profiles"]]
        return emit(result, args.json, human)
    if args.action == "show":
        profile = profiles.get(args.name or "")
        if not profile:
            return emit({"ok": False, "errors": [f"unknown profile: {args.name or '(missing)'}; see profile list"]}, args.json)
        result = {"ok": True, "id": args.name, **profile}
        human = [f"{args.name}: {profile.get('name')} — {profile.get('description')}",
                 "keys: " + ", ".join(f"{k}={v!r}" for k, v in profile.get("keys", {}).items()),
                 "expected: " + profile.get("expected", "")]
        for n in profile.get("notes", []):
            human.append("note: " + n)
        return emit(result, args.json, human)
    if args.action == "apply":
        profile = profiles.get(args.name or "")
        if not profile:
            return emit({"ok": False, "errors": [f"unknown profile: {args.name or '(missing)'}; see profile list"]}, args.json)
        suite, domain = suite_info(schema, args.suite, args.domain)
        try:
            backend = DefaultsBackend(domain)
            raw = backend.read_all()
        except CLIError as exc:
            return emit({"ok": False, "errors": [str(exc)], "suite": suite, "domain": domain}, args.json)
        result, rc = apply_changes(
            schema, backend, raw, profile.get("keys", {}),
            suite=suite, dry_run=args.dry_run, no_broadcast=args.no_broadcast,
            allow_risky=False,
        )
        result.update({"suite": suite, "domain": domain, "profile": args.name,
                       "name": profile.get("name"), "expected": profile.get("expected", "")})
        warnings = list(result.get("warnings", []))
        if profile.get("recommended_suite") and suite != profile["recommended_suite"]:
            warnings.append(f"profile {args.name} 建議用 --suite {profile['recommended_suite']}（目前 {suite}）")
        warnings.extend(profile.get("notes", []))
        result["warnings"] = warnings
        human = format_diff(result.get("changes", []))
        if result.get("dry_run"):
            human.insert(0, "(dry-run; nothing written)")
        if result.get("expected"):
            human.append("expected: " + result["expected"])
        return emit(result, args.json, human)
    return emit({"ok": False, "errors": [f"unknown profile action: {args.action}"]}, args.json)


def cmd_backup(args) -> int:
    schema = load_schema()
    suite, domain = suite_info(schema, args.suite, args.domain)
    try:
        raw = DefaultsBackend(domain).read_all()
    except CLIError as exc:
        return emit({"ok": False, "errors": [str(exc)], "suite": suite, "domain": domain}, args.json)
    excluded_sensitive = sorted(k for k, e in schema["keys"].items() if e.get("sensitive"))
    managed_schema_keys = sorted(
        k for k, e in schema["keys"].items()
        if e.get("writable", True) and not e.get("sensitive") and not e.get("internal") and not e.get("deprecated")
    )
    present = {}
    for key in sorted(raw):
        entry = schema["keys"].get(key)
        if entry is not None:
            if (entry.get("sensitive") or not entry.get("writable", True)
                    or entry.get("internal") or entry.get("deprecated")):
                continue
            present[key] = raw[key]
        elif is_dynamic_key(schema, key):
            present[key] = raw[key]
    included = sorted(present)
    absent = [k for k in managed_schema_keys if k not in present]
    backup = {
        "version": 1,
        "suite": suite,
        "domain": domain,
        "created_at": datetime.now(timezone.utc).isoformat(),
        "present": present,
        "absent": absent,
        "excluded_sensitive": excluded_sensitive,
    }
    if args.out:
        out_path = Path(args.out)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        fd = None
        tmp_path = None
        try:
            fd, tmp_path = tempfile.mkstemp(prefix=".yabomish-backup-", dir=str(out_path.parent))
            os.fchmod(fd, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8") as fh:
                fd = None
                json.dump(backup, fh, ensure_ascii=False, indent=2)
                fh.write("\n")
            os.replace(tmp_path, out_path)
            tmp_path = None
        finally:
            if fd is not None:
                os.close(fd)
            if tmp_path is not None:
                try:
                    os.unlink(tmp_path)
                except OSError:
                    pass
        result = {"ok": True, "file": str(out_path), "suite": suite, "domain": domain,
                  "keys": len(included) + len(absent), "present": len(included),
                  "absent": len(absent), "excluded_sensitive": excluded_sensitive}
        human = [f"backup written: {out_path} ({len(included)} present, {len(absent)} absent; "
                 f"sensitive excluded: {', '.join(excluded_sensitive) or 'none'})"]
        return emit(result, args.json, human)
    result = {"ok": True, **backup, "keys": len(included) + len(absent), "present_count": len(included)}
    if args.json:
        return emit(result, args.json)
    print(json.dumps(backup, ensure_ascii=False, indent=2))
    return 0


def cmd_restore(args) -> int:
    schema = load_schema()
    suite, domain = suite_info(schema, args.suite, args.domain)
    try:
        backup = load_json_file(args.file)
        if not isinstance(backup.get("present"), dict) or not isinstance(backup.get("absent"), list):
            raise CLIError("invalid backup format (expected present object and absent array)")
        if not args.force_suite:
            mismatch = []
            if backup.get("suite") and backup["suite"] != suite:
                mismatch.append(f"suite {backup['suite']} != {suite}")
            if backup.get("domain") and backup["domain"] != domain:
                mismatch.append(f"domain {backup['domain']} != {domain}")
            if mismatch:
                raise CLIError(
                    "backup target mismatch (" + ", ".join(mismatch) + "); "
                    "use the matching --suite/--domain or pass --force-suite"
                )
        backend = DefaultsBackend(domain)
        raw = backend.read_all()
    except CLIError as exc:
        return emit({"ok": False, "errors": [str(exc)], "suite": suite, "domain": domain}, args.json)

    schema_keys = schema["keys"]
    managed_schema_keys = sorted(
        k for k, e in schema_keys.items()
        if e.get("writable", True) and not e.get("sensitive") and not e.get("internal") and not e.get("deprecated")
    )
    changes: dict = {}
    errors: list[str] = []
    for key, value in backup["present"].items():
        entry = schema_keys.get(key)
        if entry is not None:
            if entry.get("sensitive"):
                errors.append(f"backup contains sensitive key: {key}")
                continue
            if not entry.get("writable", True) or entry.get("internal") or entry.get("deprecated"):
                continue
        elif not is_dynamic_key(schema, key):
            errors.append(f"backup contains unknown key: {key}")
            continue
        if key in raw and type(raw[key]) is type(value) and raw[key] == value:
            continue
        changes[key] = value
    for key in backup["absent"]:
        entry = schema_keys.get(key)
        if entry is None and not is_dynamic_key(schema, key):
            errors.append(f"backup contains unknown key: {key}")
            continue
        if entry is not None and (entry.get("sensitive") or not entry.get("writable", True)
                                  or entry.get("internal") or entry.get("deprecated")):
            continue
        if key in raw and key not in backup["present"]:
            changes.setdefault(key, None)
    # Delete managed/dynamic keys added after the backup (exact snapshot restore).
    for key in managed_schema_keys:
        if key not in backup["present"] and key in raw:
            changes.setdefault(key, None)
    for key in raw:
        if is_dynamic_key(schema, key) and key not in backup["present"]:
            changes.setdefault(key, None)
    if errors:
        return emit({"ok": False, "errors": errors, "suite": suite, "domain": domain}, args.json)
    result, rc = apply_changes(
        schema, backend, raw, changes,
        suite=suite, dry_run=args.dry_run, no_broadcast=args.no_broadcast,
        allow_risky=args.allow_risky,
    )
    result.update({"suite": suite, "domain": domain, "restored_from": args.file})
    human = format_diff(result.get("changes", []))
    if result.get("dry_run"):
        human.insert(0, "(dry-run; nothing written)")
    return emit(result, args.json, human)


# --- argparse ----------------------------------------------------------------


def add_common(p: argparse.ArgumentParser, *, suite: bool = True, dry_run: bool = False,
               flags: bool = False) -> None:
    p.add_argument("--json", action="store_true", help="output machine-readable JSON")
    if suite:
        p.add_argument("--suite", default=os.environ.get("YABOMISHCTL_SUITE", JSON_DEFAULT_SUITE),
                       choices=["stable", "dev", "nano"], help="target variant suite (default: stable)")
        p.add_argument("--domain", default=None, help="override UserDefaults domain (testing/advanced)")
    if dry_run:
        p.add_argument("--dry-run", action="store_true", help="validate and show diff; write nothing")
    if flags:
        p.add_argument("--allow-risky", action="store_true", help="allow writing risky keys")


def add_no_broadcast(p: argparse.ArgumentParser) -> None:
    p.add_argument("--no-broadcast", action="store_true", help="skip prefsChanged notification (tests/CI)")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="yabomishctl",
        description="Yabomish safe local settings CLI (schema-driven; no network, no shell execution)",
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("schema", help="print the settings schema")
    add_common(p, suite=False)
    p.set_defaults(func=cmd_schema)

    p = sub.add_parser("get", help="read effective settings (defaults merged; secrets redacted)")
    p.add_argument("keys", nargs="*", help="keys to read (default: all)")
    add_common(p)
    p.set_defaults(func=cmd_get)

    p = sub.add_parser("validate", help="validate key=value assignments or a JSON file without writing")
    p.add_argument("pairs", nargs="*", help="key=value assignments")
    p.add_argument("--from", dest="from_file", help="JSON object file (or - for stdin)")
    add_common(p, flags=True)
    p.set_defaults(func=cmd_validate)

    p = sub.add_parser("set", help="set one key (value 'null' unsets it back to default)")
    p.add_argument("key")
    p.add_argument("value")
    add_common(p, dry_run=True, flags=True)
    add_no_broadcast(p)
    p.set_defaults(func=cmd_set)

    p = sub.add_parser("apply", help="atomically apply a JSON object of settings")
    p.add_argument("--from", dest="from_file", required=True, help="JSON object file (or - for stdin)")
    add_common(p, dry_run=True, flags=True)
    add_no_broadcast(p)
    p.set_defaults(func=cmd_apply)

    prof = sub.add_parser("profile", help="list/show/apply built-in scenario templates")
    psub = prof.add_subparsers(dest="action", required=True)
    p = psub.add_parser("list", help="list profiles")
    add_common(p, suite=False)
    p.set_defaults(func=cmd_profile, name=None)
    p = psub.add_parser("show", help="show one profile")
    p.add_argument("name")
    add_common(p, suite=False)
    p.set_defaults(func=cmd_profile)
    p = psub.add_parser("apply", help="apply a profile with diff")
    p.add_argument("name")
    add_common(p, dry_run=True)
    add_no_broadcast(p)
    p.set_defaults(func=cmd_profile)

    p = sub.add_parser("backup", help="export a restorable settings snapshot (excludes secrets)")
    p.add_argument("--out", help="write backup JSON to this file (mode 0600); default: stdout")
    add_common(p)
    p.set_defaults(func=cmd_backup)

    p = sub.add_parser("restore", help="restore a backup snapshot")
    p.add_argument("file", help="backup JSON file (or - for stdin)")
    p.add_argument("--force-suite", action="store_true", help="allow restoring into a different suite/domain than the backup")
    add_common(p, dry_run=True, flags=True)
    add_no_broadcast(p)
    p.set_defaults(func=cmd_restore)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return args.func(args)
    except CLIError as exc:
        if getattr(args, "json", False):
            print(json.dumps({"ok": False, "errors": [str(exc)]}, ensure_ascii=False))
        else:
            print(f"error: {exc}", file=sys.stderr)
        return 1
    except BackendError as exc:
        if getattr(args, "json", False):
            print(json.dumps({"ok": False, "errors": [str(exc)]}, ensure_ascii=False))
        else:
            print(f"error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
