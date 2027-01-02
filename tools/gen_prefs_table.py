#!/usr/bin/env python3
"""Generate Yabomish settings reference + machine-readable schema from source.

Single source of truth for agent tooling (`tools/yabomishctl.py`):

  docs/settings-reference.md  human table (keys, types, defaults, constraints, notes)
  docs/settings-schema.json   machine schema: types, defaults, allowed values,
                              ranges, dependencies, variant availability,
                              sensitive/risky flags, suite domains

Key set = union of `forKey:` literals in the IM (`YabomishIM/Sources/Prefs.swift`
plus `Prefs+*.swift`) and the settings app (`YabomishPrefs/Sources/PrefsStore.swift`
plus `PrefsStore+*.swift`), plus the known optional coordinate keys
(`modeIndicatorX/Y`). Defaults come from the IM's `loadSnapshot()` (authority) or,
for store-only keys, from the store getter. Variant availability (`nano` vs
`stable/dev`) is derived from `#if !MINIMAL` blocks in those files.

Usage:
    python3 tools/gen_prefs_table.py                 # write docs + schema
    python3 tools/gen_prefs_table.py --check         # exit 1 if either is stale
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PREFS = ROOT / "YabomishIM/Sources/Prefs.swift"
STORE = ROOT / "YabomishPrefs/Sources/PrefsStore.swift"
OUT = ROOT / "docs/settings-reference.md"
SCHEMA_OUT = ROOT / "docs/settings-schema.json"
SCHEMA_VERSION = 1

SUITES = {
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
}
BROADCAST = "com.yabomish.prefsChanged"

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
    "modeIndicatorFontSize": "右下狀態窗圖示大小（10–24 pt，預設 13；只影響常駐右下狀態窗的炸蝦標）",
    "modeIndicatorBgOpacity": "右下狀態窗背景透明度（0.3–1.0，預設 0.85；只套底色，圖示保持不透明）",
}

# Curated constraints / metadata keyed by UserDefaults key. Keep descriptions
# short; the reference table shows them plus allowed values / ranges.
KEY_META = {
    "aiAPIKey": {"writable": False, "description": "AI API key（敏感；由設定程式管理 Keychain；CLI 只讀遮蔽、不寫入、不匯出、不進模版）", "sensitive": True},
    "aiAPIMode": {"allowed": ["chat_completions"], "description": "API 請求格式（目前僅 chat_completions）"},
    "aiBaseURL": {"pattern": r"^https?://", "risky": True, "description": "HTTP API base URL（需 http:// 或 https://；aiMode=http 時使用）"},
    "aiCommand": {"risky": True, "description": "本機指令樣板（argv 以空白切；{prompt}/{clip} 佔位符；CLI 只寫設定不執行）"},
    "aiExtra": {"validate": "json_object", "description": "進階 JSON body 參數（空字串或 JSON 物件字串）"},
    "aiMode": {"allowed": ["cli", "http"], "description": "AI 後端：cli=本機指令／http=API 端點"},
    "aiModel": {"description": "API 模型名稱（aiMode=http 時使用）"},
    "aiSetupDone": {"variants": ["stable", "dev"], "description": "AI 精靈是否完成過（設定程式本地）"},
    "allowSecureInput": {"risky": True, "description": "密碼／安全欄位放行（安全期間 debug 與學習靜音）"},
    "appearanceMode": {"allowed": ["auto", "light", "dark"], "description": "介面外觀"},
    "arrowNavigateSuggest": {"depends_on": [{"key": "suggestEnabled", "equals": True}], "description": "聯想態方向鍵瀏覽候選（關閉＝穿透給 app）"},
    "bigramSuggest": {"deprecated": True, "writable": False, "type": "bool", "default": False, "description": "已遷移（舊版聯想總開關）"},
    "charSuggest": {"depends_on": [{"key": "suggestEnabled", "equals": True}], "description": "字級聯想"},
    "composingCodeCase": {"allowed": ["lower", "upper"]},
    "corpusVariant": {"allowed": ["lite", "full", "none"], "description": "語料下載等級（none=不下載，已裝語料照用）"},
    "currentContext": {"risky": True, "optional": True, "pattern": r"^([a-z]{2})?$", "description": "目前語境碼（兩個小寫字母或空）"},
    "cursorHorizontal": {"depends_on": [{"key": "panelPosition", "equals": "cursor"}], "description": "游標模式候選橫向排列"},
    "debugMode": {"description": "寫 debug.log"},
    "domainOrder": {"type": "string_array", "default": [], "description": "專業詞庫排序（字串陣列）"},
    "emojiFirst": {"depends_on": [{"key": "suggestEnabled", "equals": True}], "description": "Emoji 聯想優先"},
    "emojiSuggest": {"depends_on": [{"key": "suggestEnabled", "equals": True}], "description": "Emoji 聯想"},
    "engFontName": {"optional_empty": True, "depends_on": [{"key": "englishStyleLinked", "equals": False}], "description": "英文候選字體（空＝沿用中文）"},
    "engPanelAlpha": {"min": 0.0, "max": 1.0, "depends_on": [{"key": "englishStyleLinked", "equals": False}], "description": "英文固定窗透明度（0=沿用 fixedAlpha；0.3–1.0 覆寫）"},
    "engTextColor": {"optional_empty": True, "format": "hex_color", "depends_on": [{"key": "englishStyleLinked", "equals": False}], "description": "英文候選字色（空＝沿用中文；#RRGGBB）"},
    "englishNextWord": {"depends_on": [{"key": "englishSuggest", "equals": True}], "description": "英文 next-word 預測"},
    "englishPanelMode": {"allowed": ["cursor", "fixed", "inherit"], "description": "英文候選窗定位"},
    "englishStyleLinked": {"description": "英文候選樣式跟隨中文（true）；false 時 eng* 三鍵生效"},
    "englishSuggest": {"description": "英文字典補全聯想"},
    "englishToggleKey": {"allowed": ["shift", "capslock", "both", "none"], "description": "中英切換鍵"},
    "fixedAlignment": {"allowed": ["left", "center", "right"], "depends_on": [{"key": "panelPosition", "equals": "fixed"}], "description": "固定窗水平對齊"},
    "fixedAlpha": {"min": 0.3, "max": 1.0, "depends_on": [{"key": "panelPosition", "equals": "fixed"}], "description": "固定窗透明度"},
    "fixedAvoidance": {"allowed": ["off", "raise", "followCursor"], "depends_on": [{"key": "panelPosition", "equals": "fixed"}], "description": "固定窗碰撞迴避"},
    "fixedAvoidanceGap": {"min": 0.0, "max": 40.0, "depends_on": [{"key": "panelPosition", "equals": "fixed"}, {"key": "fixedAvoidance", "equals": "raise"}], "description": "自動抬升間隙（px）"},
    "fixedFontSize": {"min": 10.0, "max": 30.0, "depends_on": [{"key": "panelPosition", "equals": "fixed"}], "description": "固定窗字級"},
    "fixedYOffset": {"min": 0.0, "max": 64.0, "depends_on": [{"key": "panelPosition", "equals": "fixed"}], "description": "固定窗 Y 位移（pt）"},
    "fontSize": {"min": 10.0, "max": 30.0, "depends_on": [{"key": "panelPosition", "equals": "cursor"}], "description": "游標模式候選字級"},
    "fuzzyMatch": {"depends_on": [{"key": "suggestEnabled", "equals": True}], "description": "模糊比對"},
    "highContrast": {"description": "高對比模式"},
    "homophoneAutoExit": {"description": "同音字選字後自動退出"},
    "homophoneMultiReading": {"description": "同音字多音字讀音"},
    "inputModePolicy": {"allowed": ["remember", "resetChinese", "resetEnglish", "global"], "description": "輸入模式策略"},
    "modeIndicatorBgOpacity": {"min": 0.3, "max": 1.0, "depends_on": [{"key": "modeIndicatorStyle", "in": ["floating", "both"]}], "description": "右下狀態窗背景透明度（只套底色）"},
    "modeIndicatorFontSize": {"min": 10.0, "max": 24.0, "depends_on": [{"key": "modeIndicatorStyle", "in": ["floating", "both"]}], "description": "右下狀態窗圖示大小（pt）"},
    "modeIndicatorStyle": {"allowed": ["off", "menubar", "floating", "both"], "description": "常駐模式指示器（off 預設；選單列與右下狀態窗可複選）"},
    "modeIndicatorX": {"optional": True, "min": 0.0, "max": 20000.0, "depends_on": [{"key": "modeIndicatorStyle", "in": ["floating", "both"]}], "description": "右下狀態窗 X 座標（unset=預設位置）"},
    "modeIndicatorY": {"optional": True, "min": 0.0, "max": 20000.0, "depends_on": [{"key": "modeIndicatorStyle", "in": ["floating", "both"]}], "description": "右下狀態窗 Y 座標（unset=預設位置）"},
    "outputSimplified": {"description": "繁體送出前轉簡體"},
    "panelPosition": {"allowed": ["cursor", "fixed"], "description": "候選窗位置：cursor=跟隨游標／fixed=固定底部"},
    "pendingInputMode": {"internal": True, "writable": False, "type": "string", "description": "內部：跨進程 pending 模式，讀後即移除"},
    "prefsSuite": {"internal": True, "writable": False, "type": "string", "description": "內部：dev/nano 啟動參數指定 suite"},
    "punctuationPairing": {"description": "標點配對"},
    "regionVariant": {"allowed": ["tw", "cn"], "description": "地區用詞（tw 臺灣／cn 中式）"},
    "shiftDigitOutput": {"allowed": ["symbol", "digit"], "description": "Shift+數字輸出符號或數字"},
    "showActivateToast": {"description": "模式提示統一總開關（HUD；指令回饋與錯誤不受影響）"},
    "typewriterSoundEnabled": {"description": "打字機按鍵音（設定 → 介面；預設關）"},
    "typewriterSoundVolume": {"min": 0.0, "max": 1.0, "depends_on": [{"key": "typewriterSoundEnabled", "equals": True}], "description": "打字機音效音量（0–1，預設 0.7；系統靜音仍生效；設定 → 介面）"},
    "errorSoundEnabled": {"description": "需要提醒的失敗提示音（設定 → 介面；預設關；不針對一般打字錯誤）"},
    "errorSoundVolume": {"min": 0.0, "max": 1.0, "depends_on": [{"key": "errorSoundEnabled", "equals": True}], "description": "錯誤提示音音量（0–1，預設 0.7；設定 → 介面）"},
    "spaceThumbHintLeftColor": {"format": "hex_color", "description": "左手拇指提示色（#RRGGBB）"},
    "spaceThumbHintMode": {"allowed": ["cursor", "always"], "description": "拇指提示顯示時機"},
    "spaceThumbHintOpacity": {"min": 0.1, "max": 1.0, "description": "拇指提示透明度"},
    "spaceThumbHintRightColor": {"format": "hex_color", "description": "右手拇指提示色（#RRGGBB）"},
    "spaceThumbHintSize": {"min": 4.0, "max": 16.0, "description": "拇指提示大小（pt）"},
    "suggestDisplayTimeout": {"min": 0.0, "max": 10.0, "depends_on": [{"key": "suggestEnabled", "equals": True}], "description": "一般聯想候選窗停留秒數（0=不清除；0–10 秒）"},
    "suggestEnabled": {"description": "聯想輸入總開關"},
    "suggestPreselect": {"depends_on": [{"key": "suggestEnabled", "equals": True}], "description": "聯想列預先反選第一個候選"},
    "suggestStrategy": {"allowed": ["general", "domain", "char"], "depends_on": [{"key": "suggestEnabled", "equals": True}], "description": "聯想策略：general 一般／domain 專業／char 舊字級策略（SuggestionLayerOrder 舊鍵相容）"},
    "suggestLayerOrder": {"type": "string_array", "default": [], "description": "聯想層完整順序（字串陣列；空＝依策略推導）"},
    "syncFolder": {"risky": True, "optional": True, "description": "同步資料夾路徑（空＝本機 Application Support）"},
    "toastFontSize": {"min": 20.0, "max": 72.0, "description": "模式提示字級（pt）"},
    "toastFontStyle": {"allowed": ["system", "rounded", "serif", "heiti", "kaiti"], "description": "候選／提示字型"},
    "toastOpacity": {"min": 0.3, "max": 1.0, "description": "模式提示透明度"},
    "toastStrokeColor": {"format": "hex_color", "depends_on": [{"key": "toastStroke", "equals": True}], "description": "描邊色（#RRGGBB）"},
    "toastStrokeWidth": {"min": 0.5, "max": 4.0, "depends_on": [{"key": "toastStroke", "equals": True}], "description": "描邊粗細（px）"},
    "toastTextColor": {"format": "hex_color", "description": "候選／提示文字色（#RRGGBB）"},
    "translationTargetLanguage": {
        "allowed": ["zh-Hant", "zh-Hans", "en", "ja", "ko", "fr", "de", "es", "pt-BR", "vi", "th", "id"],
        "description": "系統翻譯（,,TR）目標語言（設定 → 翻譯；預設 zh-Hant；,,TR<lang> 可單次覆寫）",
    },
    "translationCustomCommands": {
        "validate": "translation_custom_commands",
        "description": "自定義 ,,TR<alias> 翻譯指令（設定 → 翻譯；JSON 物件：alias → BCP-47；別名 1–16 字母、最多 64 筆；空字串=無）",
    },
    "visualEffects": {"allowed": ["full", "none"], "description": "Liquid Glass 效果等級"},
    "wordCorpus": {"allowed": ["wiki", "news", "moedict"], "depends_on": [{"key": "suggestEnabled", "equals": True}], "description": "中文詞級聯想語料"},
    "wordQuickEnabled": {"description": "蝦米詞快拼（實驗；3／4 碼詞輸入；預設關；需先匯入 sharedDir/word_quick.tsv）"},
    "proofreadEnabled": {"description": "本機 deterministic 輸入校訂提示（重複字詞／詞庫查無此詞；預設關、不自動改字）"},
    "wordQuickPattern": {"default": "HHHH", "pattern": r"^[HT]{4,5}$", "description": "4 字詞排列（蝦米詞快拼）：每位置 H=首碼／T=尾碼（預設 HHHH；補碼 HHHHT＝每字首碼＋末字尾碼，共 5 碼）"},
    "wordQuickPattern3": {"default": "HHH", "pattern": r"^[HT]{3,4}$", "description": "3 字詞排列（蝦米詞快拼）：每位置 H=首碼／T=尾碼（預設 HHH；補碼 HHHT＝每字首碼＋末字尾碼，共 4 碼）"},
    "wordQuickUseMoedict": {"description": "蝦米詞快拼語料：萌典（預設開）"},
    "wordQuickUseWiki": {"description": "蝦米詞快拼語料：維基詞頻（預設開）"},
    "wordQuickUseNews": {"description": "蝦米詞快拼語料：新聞詞頻（預設開）"},
    "wordQuickWikiThreshold": {"default": 100, "allowed": [50, 100, 200], "description": "蝦米詞快拼 Wiki 詞頻門檻（50 廣／100 精簡／200 嚴）"},
    "wordQuickAdvEnabled": {"description": "蝦米詞快拼 adv（納入專業詞庫詞彙並優先；專業詞庫頁開關）"},
    "wordQuickGeneralDictEnabled": {"description": "蝦米詞快拼一般詞庫（納入一般詞庫頁已啟用的一般詞典詞彙並優先；一般詞庫頁開關）"},
    "afmCandidateCount": {"min": 1, "max": 3, "depends_on": [{"key": "afmSuggest", "equals": True}], "description": "AFM 候選數（1–3）"},
    "afmDisplayTimeout": {"min": 0.0, "max": 10.0, "depends_on": [{"key": "afmSuggest", "equals": True}], "description": "AFM 建議顯示秒數（0=不清除；0–10 秒）"},
    "afmInEnglishMode": {"depends_on": [{"key": "afmSuggest", "equals": True}], "description": "英數模式 AFM 續寫 opt-in"},
    "afmNextSentence": {"depends_on": [{"key": "afmSuggest", "equals": True}], "description": "AFM 下一句建議模式"},
    "afmPauseSeconds": {"min": 0.5, "max": 10.0, "depends_on": [{"key": "afmSuggest", "equals": True}], "description": "AFM 停頓觸發秒數（0.5–10 秒）"},
    "afmSuggest": {"description": "Apple Foundation Models 停頓補全（macOS 26+；獨立於聯想輸入）"},
    "mcpEnabled": {"description": "本機 MCP helper 開關（#107；預設關；只綁 127.0.0.1，不自動開隧道）"},
    "mcpPort": {"min": 1024, "max": 65535, "description": "本機 MCP helper 監聽埠號（1024–65535，預設 8080；無效值回落 8080）"},
    "mcpVaultPath": {"risky": True, "description": "MCP vault 根目錄（由設定程式 NSOpenPanel 選取，需存在且可寫；空字串＝停用 vault 工具）"},
}


def strip_inline_comment(expr: str) -> str:
    """Drop a trailing `// ...` comment without touching `http://` inside quotes."""
    out = []
    quote = None
    i = 0
    while i < len(expr):
        ch = expr[i]
        if quote:
            out.append(ch)
            if ch == "\\" and i + 1 < len(expr):
                out.append(expr[i + 1])
                i += 2
                continue
            if ch == quote:
                quote = None
        else:
            if ch in ('"', "'"):
                quote = ch
                out.append(ch)
            elif ch == "/" and i + 1 < len(expr) and expr[i + 1] == "/":
                break
            else:
                out.append(ch)
        i += 1
    return "".join(out).strip()


def parse_default(expr: str) -> str:
    """Pull the `?? <default>` tail off an expression, dropping casts/comments."""
    e = strip_inline_comment(expr.strip())
    m = re.search(r"\?\?\s*(.+)$", e)
    if not m:
        return "（無預設）"
    d = m.group(1).strip()
    while d.endswith(")") and d.count("(") < d.count(")"):
        d = d[:-1].strip()
    return d


def typed_default(raw: str, typ: str, meta: dict):
    """Convert extracted default expression into a JSON value (best effort)."""
    if "default" in meta:
        return meta["default"]
    if raw in ("（無預設）", "（見程式碼）"):
        return None
    s = raw.strip()
    if typ == "Bool":
        return True if s == "true" else False if s == "false" else None
    if typ == "Int":
        try:
            return int(float(s))
        except ValueError:
            return None
    if typ in ("Double", "CGFloat"):
        try:
            return float(s)
        except ValueError:
            return None
    if typ == "[String]":
        return [] if s == "[]" else None
    if typ == "String":
        if s == "nil":
            return None
        if s.startswith('"') and s.endswith('"'):
            try:
                return json.loads(s)
            except json.JSONDecodeError:
                return s[1:-1]
        return s
    return s if s else None


def extract_im_snapshot(src: str) -> dict:
    """key -> {type, default, raw_default} from loadSnapshot()."""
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
        raw = parse_default(expr)
        out[km.group(1)] = {"type": typ, "default": raw, "raw_default": raw}
    return out


def extract_store(src: str) -> dict:
    """key -> {type, default, raw_default} from PrefsStore getters."""
    out = {}
    for m in re.finditer(r"var\s+(\w+)\s*:\s*([^\{]+)\{", src):
        typ = m.group(2).strip()
        seg = src[m.end():m.end() + 500]
        km = re.search(r'forKey:\s*"([^"]+)"', seg)
        if not km:
            continue
        key = km.group(1)
        if key in out:
            continue
        dm = re.search(r"\?\?\s*([^;\n}]+)", seg)
        raw = parse_default("?? " + dm.group(1).strip()) if dm else "（無預設）"
        out[key] = {"type": typ, "default": raw, "raw_default": raw}
    return out


def minimal_excluded_keys(src: str) -> set:
    """Keys appearing inside #if !MINIMAL blocks (not available in nano)."""
    keys = set()
    depth = 0
    for line in src.splitlines():
        stripped = line.strip()
        if stripped == "#if !MINIMAL":
            depth += 1
            continue
        if stripped.startswith("#if ") and depth > 0:
            depth += 1
            continue
        if stripped == "#endif":
            if depth > 0:
                depth -= 1
            continue
        if depth > 0:
            keys.update(re.findall(r'forKey:\s*"([^"]+)"', line))
    return keys


# Scenario templates (issue #52): safe, versioned groups of writable keys.
# Every key/value is validated against the generated schema before writing.
PROFILES = {
    "writing": {
        "name": "文書／編輯",
        "description": "方向鍵不搶游標、關閉 AFM 干擾；適合長文與一般編輯。",
        "keys": {
            "arrowNavigateSuggest": False,
            "suggestPreselect": False,
            "afmSuggest": False,
        },
        "expected": "方向鍵回到 app；停頓時不彈 AFM 建議；聯想列不預先反白。",
    },
    "speed-typing": {
        "name": "極速打字",
        "description": "游標模式、橫向候選、聯想預先反白，保留字級聯想並關閉 AFM。",
        "keys": {
            "suggestEnabled": True,
            "panelPosition": "cursor",
            "cursorHorizontal": True,
            "suggestPreselect": True,
            "charSuggest": True,
            "afmSuggest": False,
        },
        "expected": "候選窗跟隨游標橫向顯示；聯想第一個候選反白，數字鍵可直接選。",
    },
    "local-ai": {
        "name": "本機 AI 補句",
        "description": "開啟 AFM 停頓補全（macOS 26+ Apple Intelligence；需系統已啟用）。",
        "keys": {
            "suggestEnabled": True,
            "afmSuggest": True,
            "afmCandidateCount": 2,
            "afmPauseSeconds": 1.2,
            "afmDisplayTimeout": 6.0,
            "afmNextSentence": False,
            "afmInEnglishMode": False,
        },
        "expected": "停頓約 1.2 秒出現 2 條 AFM 建議，6 秒後自動消失（停在非中文模式時不補英文）。",
        "notes": ["需 macOS 26 以上與已啟用的 Apple Intelligence；AFM 預設關閉。"],
    },
    "low-distraction": {
        "name": "低干擾",
        "description": "關閉模式提示 HUD 與常駐指示器、聯想與拆碼提示，畫面最小化。",
        "keys": {
            "showActivateToast": False,
            "modeIndicatorStyle": "off",
            "suggestEnabled": False,
            "afmSuggest": False,
            "showCodeHint": False,
            "suggestPreselect": False,
        },
        "expected": "切換中英不再顯示中央 HUD；無常駐指示器；聯想列不主動出現。",
    },
    "english-bilingual": {
        "name": "英文雙語",
        "description": "英文聯想與 next-word 開啟、英文候選跟隨游標、Shift 快按切換。",
        "keys": {
            "englishSuggest": True,
            "englishNextWord": True,
            "englishPanelMode": "cursor",
            "englishToggleKey": "shift",
            "englishStyleLinked": True,
            "afmInEnglishMode": False,
        },
        "expected": "英文模式打前綴有單字補全，空格落詞後有 next-word 候選。",
    },
    "debug": {
        "name": "除錯／開發",
        "description": "開啟 debug.log 與拆碼提示；建議只在 dev suite 使用。",
        "recommended_suite": "dev",
        "keys": {
            "debugMode": True,
            "showCodeHint": True,
            "composingCodeCase": "lower",
        },
        "expected": "IM 開始寫 debug.log；送字後顯示拆碼提示。",
        "notes": ["不建議直接套在 stable；可用 --suite dev。恢復：備份或將 debugMode=false。"],
    },
}


def group_of(key: str) -> str:
    for prefix, label in [
        ("suggest", "聯想"), ("arrowNavigate", "聯想"), ("wordCorpus", "聯想"),
        ("wordQuick", "輸入"),
        ("charSuggest", "聯想"), ("fuzzyMatch", "聯想"), ("emojiFirst", "聯想"),
        ("english", "英文"), ("eng", "英文"), ("ai", "AI"),
        ("fixed", "候選窗"), ("panel", "候選窗"), ("cursor", "候選窗"), ("composing", "候選窗"),
        ("toast", "提示"), ("showActivate", "提示"), ("showCode", "提示"), ("modeIndicator", "提示"),
        ("font", "字級"), ("spaceThumb", "Space 拇指提示"),
        ("domain", "詞庫"), ("homophone", "同音字"), ("inputMode", "模式"),
        ("appMode", "模式"), ("region", "繁簡"), ("outputSimplified", "繁簡"),
        ("translation", "翻譯"),
        ("mcp", "MCP"),
    ]:
        if key.lower().startswith(prefix.lower()):
            return label
    return "其他"


def type_name(swift_type: str, meta: dict) -> str:
    if "type" in meta:
        return meta["type"]
    t = swift_type.strip()
    if t in ("Bool",):
        return "bool"
    if t in ("Int",):
        return "int"
    if t in ("Double", "CGFloat"):
        return "double"
    if t in ("[String]",):
        return "string_array"
    if t in ("String", "String?"):
        return "string"
    if t == "?":
        return "string"
    return "string"


def constraint_summary(entry: dict) -> str:
    parts = []
    if entry.get("allowed"):
        parts.append("允許：" + "／".join(str(v) for v in entry["allowed"]))
    if entry.get("min") is not None or entry.get("max") is not None:
        lo = entry.get("min", "")
        hi = entry.get("max", "")
        parts.append(f"範圍：{lo}–{hi}")
    if entry.get("pattern"):
        parts.append(f"格式：{entry['pattern']}")
    if entry.get("format") == "hex_color":
        parts.append("格式：#RRGGBB" + ("（可空）" if entry.get("optional_empty") else ""))
    if entry.get("validate") == "json_object":
        parts.append("格式：JSON 物件或空字串")
    if entry.get("validate") == "translation_custom_commands":
        parts.append("格式：JSON 物件 alias→BCP-47（別名 1–16 字母、最多 64 筆）")
    if entry.get("depends_on"):
        deps = []
        for d in entry["depends_on"]:
            if "equals" in d:
                deps.append(f"{d['key']}={d['equals']}")
            elif "in" in d:
                deps.append(f"{d['key']}∈{{{'／'.join(map(str, d['in']))}}}")
        parts.append("依賴：" + "、".join(deps))
    if entry.get("sensitive"):
        parts.append("敏感")
    if entry.get("risky"):
        parts.append("風險鍵")
    if entry.get("deprecated"):
        parts.append("已淘汰")
    if entry.get("internal"):
        parts.append("內部")
    if entry.get("variants") and "nano" not in entry["variants"]:
        parts.append("不含 nano")
    return "；".join(parts)


def build_entries(im_src: str, store_src: str) -> dict:
    im = extract_im_snapshot(im_src)
    st = extract_store(store_src)
    raw = {}
    for k, v in st.items():
        raw[k] = v
    for k, v in im.items():
        raw[k] = v  # IM 權威優先
    for k in re.findall(r'forKey:\s*"([^"]+)"', im_src):
        if k not in raw:
            raw[k] = {"type": "?", "default": "（見程式碼）", "raw_default": "（見程式碼）"}
    # optional coordinate keys (Prefs.swift uses constants, not a forKey literal)
    raw.setdefault("modeIndicatorX", {"type": "Double", "default": "（無預設）", "raw_default": "（無預設）"})
    raw.setdefault("modeIndicatorY", {"type": "Double", "default": "（無預設）", "raw_default": "（無預設）"})

    minimal_excluded = minimal_excluded_keys(im_src) | minimal_excluded_keys(store_src)
    entries = {}
    for key in sorted(raw):
        info = raw[key]
        meta = dict(KEY_META.get(key, {}))
        typ = type_name(info["type"], meta)
        default = typed_default(info["raw_default"], info["type"], meta)
        entry = {
            "type": typ,
            "default": default,
            "group": group_of(key),
            "description": meta.pop("description", PLUMBING.get(key, "")),
            "variants": meta.pop("variants", ["stable", "dev"] if key in minimal_excluded else ["stable", "dev", "nano"]),
            "sensitive": bool(meta.pop("sensitive", False)),
            "risky": bool(meta.pop("risky", False)),
            "writable": bool(meta.pop("writable", True)),
            "internal": bool(meta.pop("internal", False)),
            "deprecated": bool(meta.pop("deprecated", False)),
        }
        entry.update(meta)
        if key in ("syncFolder", "currentContext") and typ == "string" and raw[key]["raw_default"] == "（無預設）":
            entry["optional"] = True
        entries[key] = entry
    return entries


def build_markdown(entries: dict) -> str:
    lines = [
        "# Yabomish 設定參考（自動生成）",
        "",
        "> **勿手改本檔** — 由 `tools/gen_prefs_table.py` 從 `YabomishIM/Sources/Prefs.swift`",
        "> 與 `YabomishPrefs/Sources/PrefsStore.swift` 的 `forKey:` 字面值生成（鍵名／預設值以",
        "> IM 的 `loadSnapshot()` 為權威）。改了 prefs 就重跑：`python3 tools/gen_prefs_table.py`",
        "> 機器可讀 schema：`docs/settings-schema.json`；CLI：`tools/yabomishctl.py`。",
        "",
        f"共 {len(entries)} 個鍵。**改完設定要讓 IM 收到廣播才即時生效**：`tools/yabomishctl.py` 會自動廣播；",
        "`defaults write <suite> <key> <value>` 不會通知 IM，需重啟 IM 或補發",
        "`com.yabomish.prefsChanged` 分散式通知。",
        "",
        "動態鍵：`domain_*`（專業詞庫開關，bool，由設定程式或 ContextProfile 管理）與 `appModeMemory`、`downloadedCorpusVariant`、`globalEnglishMode`（IM 執行期狀態，通常不需手動設定）不在固定清單。",
        "",
    ]
    groups = {}
    for k, v in entries.items():
        groups.setdefault(v["group"], []).append((k, v))
    for g in sorted(groups, key=lambda x: (x == "其他", x)):
        lines += [f"## {g}", "", "| 鍵 | 型別 | 預設 | 允許值／範圍 | 備註 |", "|---|---|---|---|---|"]
        for k, v in sorted(groups[g]):
            default = "" if v["default"] is None else f"`{json.dumps(v['default'], ensure_ascii=False)}`"
            if v.get("optional") and v["default"] is None:
                default = "（未設定）"
            lines.append(
                f"| `{k}` | {v['type']} | {default or '`null`'} | {constraint_summary(v)} | {v['description']} |"
            )
        lines.append("")
    return "\n".join(lines) + "\n"


def build_schema(entries: dict) -> dict:
    # profile sanity: keys must exist, be writable and never sensitive/risky
    for name, profile in PROFILES.items():
        for key, value in profile["keys"].items():
            entry = entries.get(key)
            if entry is None:
                raise SystemExit(f"profile {name}: unknown key {key}")
            if not entry.get("writable") or entry.get("internal") or entry.get("deprecated"):
                raise SystemExit(f"profile {name}: key {key} is not writable")
            if entry.get("sensitive") or entry.get("risky"):
                raise SystemExit(f"profile {name}: key {key} is sensitive/risky")
    return {
        "version": SCHEMA_VERSION,
        "generated_by": "tools/gen_prefs_table.py",
        "broadcast": BROADCAST,
        "suites": SUITES,
        "dynamic_prefixes": {
            "domain_": "專業詞庫開關（bool，動態鍵；非固定鍵清單）",
        },
        "dynamic_keys": [
            "appModeMemory",
            "downloadedCorpusVariant",
            "globalEnglishMode",
        ],
        "keys": entries,
        "profiles": PROFILES,
    }


def main() -> int:
    args = sys.argv[1:]
    if any(a in ("-h", "--help") for a in args):
        print(__doc__)
        return 0
    unknown = [a for a in args if a != "--check"]
    if unknown:
        print(f"unknown argument(s): {' '.join(unknown)} (use --check)", file=sys.stderr)
        return 2
    check = "--check" in args
    im_src = "\n".join(
        p.read_text(encoding="utf-8")
        for p in [PREFS] + sorted(PREFS.parent.glob("Prefs+*.swift"))
    )
    store_src = "\n".join(
        p.read_text(encoding="utf-8")
        for p in [STORE] + sorted(STORE.parent.glob("PrefsStore+*.swift"))
    )
    entries = build_entries(im_src, store_src)
    md = build_markdown(entries)
    schema_text = json.dumps(build_schema(entries), ensure_ascii=False, indent=2, sort_keys=False) + "\n"

    if check:
        stale = []
        if not OUT.exists() or OUT.read_text(encoding="utf-8") != md:
            stale.append(str(OUT))
        if not SCHEMA_OUT.exists() or SCHEMA_OUT.read_text(encoding="utf-8") != schema_text:
            stale.append(str(SCHEMA_OUT))
        if stale:
            print(f"FAIL: 已過期—重跑 python3 tools/gen_prefs_table.py（{', '.join(stale)}）", file=sys.stderr)
            return 1
        print(f"OK: {OUT} 與 {SCHEMA_OUT} 與原始碼同步（{len(entries)} 鍵）")
        return 0

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(md, encoding="utf-8")
    SCHEMA_OUT.write_text(schema_text, encoding="utf-8")
    print(f"寫入 {OUT} 與 {SCHEMA_OUT}（{len(entries)} 鍵）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
