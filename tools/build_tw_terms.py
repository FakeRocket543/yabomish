#!/usr/bin/env python3
"""Build the bundled Taiwan terminology tables from OpenCC dictionaries.

Issue #58: `,,VA` converts Simplified Chinese to Traditional Chinese using
Foundation's ICU `Hans-Hant` transform. ICU only converts characters, not
mainland-vs-Taiwan vocabulary (软件 → 軟件 instead of 軟體). This tool vendors
a small, deterministic subset of OpenCC's Taiwan dictionaries so runtime stays
dependency-free:

  forward: TWPhrases.txt + TWVariants.txt  (after ICU Hans-Hant)
  reverse: TWPhrasesRev.txt               (before ICU Hant-Hans)

The generated JSON is consumed by
YabomishIM/Sources/Shared/TaiwanTerms.swift as Resources/tw_terms.json.

The `的士 -> 計程車` false-positive guard (`的士兵` must stay `的士兵`) and the
`計程車兵 -> 的士兵` repair live in code/tests, not in the data file.

Source: https://github.com/BYVoid/OpenCC (Apache-2.0). See NOTICE.
Pinned upstream commit: OPENCC_COMMIT below; downloaded files are SHA-256 verified.
Usage:
    python3 tools/build_tw_terms.py [--source-dir DIR] [--out PATH]
"""
import argparse
import hashlib
import json
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_OUT = ROOT / "YabomishIM/Resources/tw_terms.json"
OPENCC_COMMIT = "85cd9bb77114a9457f16e9cfddc2cb2cce7d96d9"
BASE_URL = f"https://raw.githubusercontent.com/BYVoid/OpenCC/{OPENCC_COMMIT}/data/dictionary/"
FILES = ["TWPhrases.txt", "TWPhrasesRev.txt", "TWVariants.txt"]
EXPECTED_SHA256 = {
    "TWPhrases.txt": "c1bad6b2c14a1c6235a10f9b7430dccc86245704e40291ada3e56a20634ce1c3",
    "TWPhrasesRev.txt": "6cbe1a2cb0356c89b6f3c7d2112f9e8de466dc9967cdf038e40cf57f8f2c2778",
    "TWVariants.txt": "245b94eb5842957e735dd44b7e7d4ff469a3643126cc8fa511adda5281e9cb86",
}

# 驗收案例（issue #58）：缺任一項代表上游資料或解析壞掉，建置直接失敗。
REQUIRED_FORWARD = {
    "的士": "計程車",
    "出租車": "計程車",
    "鼠標": "滑鼠",
    "軟件": "軟體",
    "網絡": "網路",
    "內存": "記憶體",
}
REQUIRED_REVERSE = {
    "計程車": "出租車",
    "滑鼠": "鼠標",
    "軟體": "軟件",
    "網路": "網絡",
    "記憶體": "內存",
}


def read_source(name: str, source_dir: str | None) -> str:
    if source_dir:
        data = (Path(source_dir) / name).read_bytes()
    else:
        with urllib.request.urlopen(BASE_URL + name, timeout=30) as resp:
            data = resp.read()
    digest = hashlib.sha256(data).hexdigest()
    expected = EXPECTED_SHA256[name]
    if digest != expected:
        raise SystemExit(
            f"{name}: SHA-256 mismatch ({digest}); pinned OpenCC commit {OPENCC_COMMIT} expects {expected}"
        )
    return data.decode("utf-8")


def parse_dictionary(text: str) -> dict[str, str]:
    """Return key -> first conversion value; comments/blank/identity skipped."""
    out: dict[str, str] = {}
    for raw in text.splitlines():
        line = raw.rstrip("\r\n")
        if not line or line.startswith("#") or "\t" not in line:
            continue
        key, rest = line.split("\t", 1)
        values = rest.split()
        if not key or not values:
            continue
        value = values[0]
        if key == value:
            continue
        out[key] = value
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--source-dir", help="Directory containing OpenCC dictionary .txt files (default: fetch upstream)")
    ap.add_argument("--out", default=str(DEFAULT_OUT))
    args = ap.parse_args()

    texts = {name: read_source(name, args.source_dir) for name in FILES}
    forward = parse_dictionary(texts["TWPhrases.txt"])
    forward.update(parse_dictionary(texts["TWVariants.txt"]))
    reverse = parse_dictionary(texts["TWPhrasesRev.txt"])

    for key, value in REQUIRED_FORWARD.items():
        if forward.get(key) != value:
            print(f"missing/changed forward entry: {key} -> {forward.get(key)!r} (expected {value!r})", file=sys.stderr)
            return 1
    for key, value in REQUIRED_REVERSE.items():
        if reverse.get(key) != value:
            print(f"missing/changed reverse entry: {key} -> {reverse.get(key)!r} (expected {value!r})", file=sys.stderr)
            return 1

    payload = {
        "version": 1,
        "source": f"OpenCC@{OPENCC_COMMIT} TWPhrases/TWPhrasesRev/TWVariants (Apache-2.0)",
        "forward": dict(sorted(forward.items())),
        "reverse": dict(sorted(reverse.items())),
    }
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(payload, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"wrote {out}: forward={len(forward)} reverse={len(reverse)} bytes={out.stat().st_size}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
