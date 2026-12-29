#!/usr/bin/env python3
"""Generate the Yabomish settings reference table from source (single source of truth).

Why generated: Prefs.swift has ~75 static keys and keeps growing (englishPanelMode,
englishNextWord, inputModePolicy were added within one session). A hand-written
key table drifts and then an AI agent confidently writes the wrong key/domain.

Key set = union of `forKey:` literals in the IM (`YabomishIM/Sources/Prefs.swift`)
and the settings app (`YabomishPrefs/Sources/PrefsStore.swift`). Defaults come
from the IM's `loadSnapshot()` (authority) or, for keys only the store reads,
from the store's getter.

Usage:
    python3 tools/gen_prefs_table.py                 # write docs/settings-reference.md
    python3 tools/gen_prefs_table.py --check         # exit 1 if the doc is stale
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PREFS = ROOT / "YabomishIM/Sources/Prefs.swift"
STORE = ROOT / "YabomishPrefs/Sources/PrefsStore.swift"
OUT = ROOT / "docs/settings-reference.md"

PLUMBING = {
    "pendingInputMode": "內部：跨進程 pending 模式，讀後即移除",
    "prefsSuite": "內部：dev/nano 啟動參數指定 suite",
    "syncFolder": "路徑設定（可空）",
    "currentContext": "路徑設定（可空）",
    "bigramSuggest": "已遷移（舊版聯想總開關）",
    "hasSeenWelcome": "精靈是否已看過（設定程式本地）",
    "aiSetupDone": "AI 精靈是否完成過（設定程式本地，IM 不讀）",
    "domainOrder": "專業詞庫排序（陣列）",
    "suggestLayerOrder": "聯想層完整順序（陣列）",
    "composingCodeCase": "中文組字字碼顯示大小寫（lower=abc／upper=ABC；僅顯示，不影響查表）",
    "showActivateToast": "模式提示統一總開關（模式切換／特殊模式進出／Caps Lock abc/ABC／切入提示；指令回饋與錯誤訊息不受影響）",
    "modeIndicatorStyle": "常駐模式指示器（off 預設／menubar／floating／both；選單列與右下狀態窗可複選；只顯示 Yabomish 內部模式，不改系統 Input Source 圖示）",
    "modeIndicatorFontSize": "右下狀態窗字級（10–24 pt，預設 13；只影響常駐右下狀態窗）",
    "modeIndicatorBgOpacity": "右下狀態窗背景透明度（0.3–1.0，預設 0.85；只套底色，文字保持不透明）",
}


def parse_default(expr: str) -> str:
    """Pull the `?? <default>` tail off an expression, dropping casts and comments."""
    e = expr.strip()
    # drop trailing // comments (loadSnapshot clamps with inline comments)
    e = re.sub(r"\s*//.*$", "", e).strip()
    m = re.search(r"\?\?\s*(.+)$", e)
    if not m:
        return "（無預設）"
    d = m.group(1).strip()
    # drop trailing ')' that belongs to an enclosing cast: "0.35)" / "6.0))"
    while d.endswith(")") and d.count("(") < d.count(")"):
        d = d[:-1].strip()
    return d


def extract_im_snapshot(src: str) -> dict:
    """key -> {type, default} from loadSnapshot()."""
    i = src.index("private static func loadSnapshot() -> Snapshot {")
    j = src.index("\n    }", i)
    block = src[i:j]
    out = {}
    for m in re.finditer(r"s\.(\w+)\s*=\s*([^\n]+)", block):
        expr = m.group(2).strip()
        km = re.search(r'forKey:\s*"([^"]+)"', expr)
        if not km:
            continue
        tm = re.search(r"as\?\s*(\w+)", expr)
        typ = tm.group(1) if tm else ("String" if "string(forKey" in expr else "?")
        out[km.group(1)] = {"type": typ, "default": parse_default(expr)}
    return out


def extract_store(src: str) -> dict:
    """key -> {type, default} from PrefsStore getters."""
    out = {}
    for m in re.finditer(r"var\s+(\w+)\s*:\s*([^\{]+)\{", src):
        typ = m.group(2).strip()
        seg = src[m.end():m.end() + 400]
        km = re.search(r'forKey:\s*"([^"]+)"', seg)
        if not km:
            continue
        key = km.group(1)
        if key in out:
            continue
        # default from `?? X` within the getter segment
        dm = re.search(r"\?\?\s*([^;\n}]+)", seg)
        default = dm.group(1).strip() if dm else "（無預設）"
        out[key] = {"type": typ, "default": default}
    return out


def group_of(key: str) -> str:
    for prefix, label in [
        ("suggest", "聯想"), ("arrowNavigate", "聯想"), ("wordCorpus", "聯想"),
        ("charSuggest", "聯想"), ("fuzzyMatch", "聯想"), ("emojiFirst", "聯想"),
        ("english", "英文"), ("eng", "英文"), ("ai", "AI"),
        ("fixed", "候選窗"), ("panel", "候選窗"), ("cursor", "候選窗"), ("composing", "候選窗"),
        ("toast", "提示"), ("showActivate", "提示"), ("showCode", "提示"), ("modeIndicator", "提示"),
        ("font", "字級"), ("spaceThumb", "Space 拇指提示"),
        ("domain", "詞庫"), ("homophone", "同音字"), ("inputMode", "模式"),
        ("appMode", "模式"), ("region", "繁簡"), ("outputSimplified", "繁簡"),
    ]:
        if key.lower().startswith(prefix.lower()):
            return label
    return "其他"


def build_markdown(keys: dict) -> str:
    lines = [
        "# Yabomish 設定參考（自動生成）",
        "",
        "> **勿手改本檔** — 由 `tools/gen_prefs_table.py` 從 `YabomishIM/Sources/Prefs.swift`",
        "> 與 `YabomishPrefs/Sources/PrefsStore.swift` 的 `forKey:` 字面值生成（鍵名／預設值以",
        "> IM 的 `loadSnapshot()` 為權威）。改了 prefs 就重跑：`python3 tools/gen_prefs_table.py`",
        "",
        f"共 {len(keys)} 個鍵。**改完設定要讓 IM 收到廣播才即時生效**（見 SKILL.md）：",
        "`defaults write <suite> <key> <value>` 不會通知 IM，需重啟 IM 或補發",
        "`com.yabomish.prefsChanged` 分散式通知。",
        "",
    ]
    groups = {}
    for k, v in keys.items():
        groups.setdefault(group_of(k), []).append((k, v))
    for g in sorted(groups, key=lambda x: (x == "其他", x)):
        lines += [f"## {g}", "", "| 鍵 | 型別 | 預設 | 備註 |", "|---|---|---|---|"]
        for k, v in sorted(groups[g]):
            lines.append(f"| `{k}` | {v['type']} | `{v['default']}` | {PLUMBING.get(k, '')} |")
        lines.append("")
    return "\n".join(lines) + "\n"


def main() -> int:
    im_src = PREFS.read_text(encoding="utf-8")
    im = extract_im_snapshot(im_src)
    st = extract_store(STORE.read_text(encoding="utf-8"))
    keys = {}
    for k, v in st.items():
        keys[k] = v
    for k, v in im.items():
        keys[k] = v  # IM 權威優先
    # Fallback: keys read/written directly in the IM (not via loadSnapshot,
    # e.g. pendingInputMode / deprecated bigramSuggest) — keep them visible
    # so the table never silently drops a real key.
    for k in re.findall(r'forKey:\s*"([^"]+)"', im_src):
        if k not in keys:
            keys[k] = {"type": "?", "default": "（見程式碼）"}
    md = build_markdown(keys)

    if "--check" in sys.argv:
        if not OUT.exists() or OUT.read_text(encoding="utf-8") != md:
            print(f"FAIL: {OUT} 已過期—重跑 python3 tools/gen_prefs_table.py", file=sys.stderr)
            return 1
        print(f"OK: {OUT} 與原始碼同步（{len(keys)} 鍵）")
        return 0

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(md, encoding="utf-8")
    print(f"寫入 {OUT}（{len(keys)} 鍵）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
