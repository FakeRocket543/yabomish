# Apple 原生框架 Phase 1 實作與驗收報告（issue #65）

日期：2026-12-30
分支：`feat/apple-frameworks-poc-phase1`（baseline `c937fe7`）
環境：macOS 27.3.1（26C91）、Xcode 27.3（27C47）、Swift 6.4.4、arm64。

## 範圍

依 `docs/audits/20261230-apple-frameworks-poc.md` 的正式化建議，Phase 1 先落兩個「官方、本機、離線、預設不自動上傳／下載」項目：

1. **Translation 系統翻譯 `,,TR`**：把剪貼簿文字翻成設定的目標語言，接進 IME 指令與設定程式。
2. **Vision OCR `,,VA` 圖片 fallback**：剪貼簿沒有文字但有圖片時，以 Apple Vision 辨識文字，沿用既有簡繁／台灣用語轉換與貼上流程。

**未納入本次 Phase 1**：App Intents 靜默背景宿主（既有 App Intents 仍會啟動偏好設定程式，屬第二階段）、Foundation Models 擴充、Speech、Writing Tools、iCloud、Core ML。

## 實作內容

### 1. `,,TR` 系統翻譯

- 指令：輸入 `,,TR` + Space；可在後綴指定本次目標，例如 `,,TRen`／`,,TRus`（英文）、`,,TRtw`（繁體）、`,,TRcn`（簡體）、`,,TRja`／`,,TRjp`、`,,TRko`／`,,TRkr`、`,,TRfr`、`,,TRde`、`,,TRes`、`,,TRpt`／`,,TRbr`、`,,TRvi`、`,,TRth`、`,,TRid`。
- 目標語言：設定 → 輸入 → **系統翻譯** 的「目標語言」；預設 `zh-Hant`（繁體中文）。可選 `zh-Hant`／`zh-Hans`／`en`／`ja`／`ko`／`fr`／`de`／`es`／`pt-BR`／`vi`／`th`／`id`。無後綴的 `,,TR` 使用設定值；後綴只影響該次翻譯，不改設定。`tr` 前綴為內建保留，自訂指令不可使用。
- 流程：讀取剪貼簿純文字 → `NLLanguageRecognizer` 判斷來源語言（信心 ≥ 0.7、領先差距 ≥ 0.2；模糊即拒絕）→ Translation framework `LanguageAvailability` 檢查 → `TranslationSession(installedSource:target:)` → 翻譯 → 透過既有 `engineDidPasteText` 貼上並還原原剪貼簿。
- 限制與行為：
  - 需 macOS 26 以上；macOS 14 目標編譯時 `Translation.framework` 為 weak link，程式在舊系統仍可啟動，執行 `,,TR` 顯示「翻譯需 macOS 26 以上」。
  - 不自動下載語言包；未安裝時提示「翻譯語言包未安裝：…（請至系統設定下載）」。
  - 文字上限 1500 字，超過明確拒絕，不靜默截斷；翻譯 timeout 30 秒，逾時以 continuation gate 立即回報，不等待未配合取消的工作。
  - 來源與目標相同、無字母、剪貼簿空白、來源模糊皆有明確 toast。
  - 併發與生命週期：`TranslationCompletionBox` 避免 detached Task 捕獲非 Sendable 的 IMK controller；each request 有 request token，session 有 generation；新 `,,TR`（含驗證失敗的新請求）會取代舊請求，不讓舊結果以「焦點已切換」名義覆蓋剪貼簿；焦點切換／組字中才走剪貼簿 fallback，且檢查 `changeCount` 與 Secure Event Input；controller 已釋放時只在未被取代、剪貼簿未變更且非安全輸入時寫入剪貼簿。
- 設定鍵：`translationTargetLanguage`（`Prefs.swift` 快照、`PrefsStore`、InputTab、schema／reference、settings skill、variant matrix）。非法值 normalized 回 `zh-Hant`。
- 程式位置：
  - `YabomishIM/Sources/Shared/TranslationSupport.swift`（純規則、語言標籤、來源偵測、錯誤訊息）
  - `YabomishIM/Sources/Shared/SystemTranslationService.swift`（Translation framework 呼叫、timeout gate）
  - `YabomishIM/Sources/YabomishInputController+Translation.swift`（IME glue、generation/client/clipboard 檢查）
  - `YabomishIM/Sources/Shared/InputEngine.swift`（`,,TR` dispatch + delegate）
  - `YabomishPrefs/Sources/InputTab.swift`（設定 picker）

### 2. `,,VA` 剪貼簿圖片 OCR

- 文字優先：`ClipboardProcessor.plainText()` 有非空文字 → 走既有 `,,VT`／`VA` 文字流程，行為不變。
- 圖片 fallback：沒有文字但剪貼簿有 image type（PNG／TIFF／JPEG／HEIC／ICNS）→ 主執行緒快照 `CGImage` → 背景 `VNRecognizeTextRequest`（`.accurate`、`usesLanguageCorrection = true`、`recognitionLanguages = ["zh-Hant", "zh-Hans", "en-US"]`）→ 依 bounding box top-to-bottom／left-to-right 組行 → `ClipboardProcessor.autoConvert`（簡→繁＋台灣用語）→ 既有 `engineDidPasteText` 貼上並還原原圖片剪貼簿。
- 讀取與預處理：`NSBitmapImageRep` 優先解 PNG/TIFF/JPEG/HEIC，`NSImage` fallback；最長邊超過 4096 先在 RGBA context 縮小；只取第一張 pasteboard image；file-URL-only 不當圖片。
- 併發與生命週期：`OCRCompletionBox`、request token + session generation、`changeCount` 檢查；新 OCR 請求會取代舊請求；焦點切換但剪貼簿未變更時把 OCR 結果放剪貼簿並提示，不靜默丟掉；剪貼簿已變更則不覆蓋；空白圖片與失敗皆有 toast；OCR 期間 `engineDidRequestClipboardOCR` 以 `showModeToast("圖片文字辨識中…")` 提示（cold start 約 14 秒）。
- 程式位置：
  - `YabomishIM/Sources/Shared/ClipboardOCR.swift`（Vision + pasteboard image helpers + 純文字組行）
  - `YabomishIM/Sources/YabomishInputController+OCR.swift`（IME glue、generation/token/clipboard 檢查）
  - `YabomishIM/Sources/Shared/InputEngine.swift`（`,,VA` fallback + delegate）
  - `ClipboardProcessor` 的既有 autoConvert 重用不變。

### 3. 設定與文件

- `translationTargetLanguage` 加入 `Prefs` snapshot、`PrefsStore`、設定程式 Input 分頁「系統翻譯」、搜尋索引、schema／reference、variant matrix、settings skill。
- 更新 `README.md`、`docs/usage.md`、`YabomishPrefs/Resources/help.md`、`site/src/content/chapters/04/07/08`、`skills/yabomish-settings/SKILL.md`。
- schema 由 83 鍵增至 **84 鍵**；所有 hardcoded 83 斷言（包含 `tools/test_skill_workflow.py` 兩處與 App 說明）同步更新。

## 自我審查修正（review findings）

Reviewer subagent 與人工自查後修正以下項目：

| 發現 | 處理 |
|---|---|
| `test_skill_workflow.py:159` 仍寫 83 鍵 | 兩處改 84 |
| 舊 `,,TR` 被新 `,,TR` 取代時誤走「焦點已切換」並污染剪貼簿 | 拆 request token vs session generation；被取代的結果靜默丟棄，不寫剪貼簿；新請求即使驗證失敗也取代舊請求 |
| OCR 只列 `zh-Hant`／`en-US`，簡體截圖可能漏辨識 | 加入 `zh-Hans`；以簡體 fixture 實測 `简体中文测试123` → `簡體中文測試123` |
| OCR 焦點切換時結果靜默消失 | 新增 clipboard changeCount 與 stale fallback：焦點切換但剪貼簿未變更 → 放剪貼簿＋toast；剪貼簿已變更 → 提示未貼上 |
| OCR 排序 comparator 非 strict weak ordering | 先嚴格按 `midY` 降冪、`minX` 升冪排序，再用容忍誤差合併同一行 |
| Translation timeout 的 `withTaskGroup` 會等待不配合取消的工作 | 改用 continuation + lock gate，timeout 立即返回；實測 0.05s timeout 約 0.138s 回報 |
| generation 只在驗證成功後 bump | request entry 就先 bump request token；避免舊請求在新請求失敗後仍貼上 |
| controller 已釋放時無條件寫剪貼簿 | 檢查 request token、secure input、changeCount 才寫 |
| variant matrix 漏列 `SystemTranslationService.swift` | 補入 compile_unit |
| OCR fallback 無引擎測試 | 新增 image-only／text+image 優先權測試，實際操作 `NSPasteboard` 後還原 |
| help.md 仍寫 83 鍵；舊系統驗證順序與文件不符 | 改 84；將 runtime availability 檢查移到剪貼簿／來源驗證之前 |

## 驗證

### 自動測試

| 檢查 | 結果 |
|---|---|
| `./yabomish.sh test` | **814 passed, 0 failed**（含 `,,TR<lang>` 後綴目標與保留前綴測試） |
| `tools/test_yabomishctl.py` | **22 tests OK** |
| `tools/test_skill_workflow.py` | **6 tests OK** |
| `python3 tools/gen_prefs_table.py --check` | OK（84 鍵，settings-reference／schema 同步） |
| `ruby tools/check-variant-matrix.rb` | **38 rows，無漂移** |
| `bash -n yabomish.sh tools/release.sh tools/appintents_metadata.sh tools/poc/run_translation_poc.sh` | 通過 |
| `git diff --check` | 通過 |
| `cd site && npm run build` | 13 pages 成功 |

### Translation 服務 harness

以正式 `TranslationSupport.swift` + `SystemTranslationService.swift` 編譯執行（macOS 27.3.1，arm64）：

- `zh-Hant → en`：約 4.0s，輸出 `The weather is nice today, so we went for a walk in the park.`
- `zh-Hant → ja`：約 0.69s，輸出 `今日は天気がとても良く、私たちは公園で散歩に行きました。`
- `en → zh-Hant`：約 0.40s，輸出 `你好，你今天過得怎麼樣？`
- hard timeout 測試：timeout 0.05s → 約 0.138s 返回 `.timeout(seconds: 1)`，不等待 translation 完成。

### OCR harness

- 一般 fixture `Apple Vision OCR test 123台灣`：cold **13,654ms**、warm **57ms**；英文、數字、繁中皆辨識；空白圖回空字串（非錯誤）。
- 簡體 fixture `简体中文测试 123`：raw `简体中文测试123`，`,,VA` post-processing → `簡體中文測試123`（`simplifiedToTraditional`）。

### 實際安裝與 live e2e

- 候選 DMG：`Yabomish-0.5.9-beta-poc1.dmg`
  - SHA-256：`744420a4838590ad72abf4b762b7d3d49c647742888ed6c08d00312f118eb73c`
  - build：`0.5.9-beta.20261230.0124.c937fe7`
  - Developer ID signed，未公證（依 PoC 流程，先試裝再決定 pre-release）。
  - x86_64 與 arm64 slice 的 `otool -L` 都確認 Translation 為 weak link，Vision 為一般 link。
- 已透過 DMG 安裝到本機：
  - `/Library/Input Methods/YabomishIM.app` → `0.5.9-beta.20261230.0124.c937fe7`
  - `/Applications/YabomishPrefs.app` → `0.5.9-beta.20261230.0124.c937fe7`
  - `codesign --verify --deep --strict` 兩者通過。
- 設定程式實際開啟 Input 頁，截圖確認「系統翻譯 → 目標語言 → 繁體中文」picker 可見。
- 以 `/tmp/e2e_live` 文字欄位 App + CLI 設定的實機輸入法（synthetic key events）驗證：
  - 預設 `zh-Hant`：剪貼簿 `The weather is nice today.`，輸入 `,,TR` + Space → 欄位出現 `今天天氣很好。`（約 1.4s）。
  - 以 `python3 tools/yabomishctl.py set translationTargetLanguage en --suite stable` 設為英文：剪貼簿 `今天天氣很好，我們去公園散步。` → 欄位出現 `The weather is nice today, so we went for a walk in the park.`；測試後以 `set translationTargetLanguage null` 還原預設。
  - 複製 PNG fixture 圖片，輸入 `,,VA` + Space → 欄位出現 `Apple Vision OCR test 123台灣`（冷啟動約 14.3s；最終 build 暖啟動約 0.2s）。
  - 每次測試後剪貼簿皆還原原內容；`YabomishPrefs` 的既有設定未被覆寫。
- 原本已存在的 `Yabomish-0.5.9-beta.dmg`（SHA-256 `c4007d5c…`）在測試建置前備份、建置後還原，未被 PoC 檔覆蓋。

## 已知限制與後續

1. `,,TR` 需 macOS 26 以上；語言包必須由系統設定安裝，headless 不做下載流程；macOS 14／15 只能顯示 runtime 訊息。
2. `,,TR` 支援語言後綴（`,,TRen`／`,,TRus`／`,,TRtw`／`,,TRcn`／`,,TRja` 等）單次指定目標，不改設定；`,,TR` 本身仍用設定程式／`yabomishctl.py set translationTargetLanguage` 的目標。
3. Translation timeout gate 保證 `translate()` 不被未完成工作卡住；`LanguageAvailability` 與 `session.isReady` 仍在前置檢查（實測為毫秒級）。
4. OCR 只取第一張剪貼簿圖片；多欄版面僅以 top-to-bottom／left-to-right 簡單排序，複雜版面可能交錯。
5. OCR 使用 `.accurate`，cold start 約 14 秒（暖機約 57ms）；辨識中提示 toast 會在 0.6 秒後淡出，長工作期間不會持續顯示進度條，屬 Phase 1 PoC 限制。
6. App Intents 第二階段（靜默背景宿主、Shortcuts UI 實跑、更多 action）不在本分支範圍。
7. 尚未 commit／push／建立 PR／公證／pre-release；本分支先保留為可試裝 PoC。

## 變更檔案

新增：

- `YabomishIM/Sources/Shared/TranslationSupport.swift`
- `YabomishIM/Sources/Shared/SystemTranslationService.swift`
- `YabomishIM/Sources/Shared/ClipboardOCR.swift`
- `YabomishIM/Sources/YabomishInputController+Translation.swift`
- `YabomishIM/Sources/YabomishInputController+OCR.swift`

修改：

- `YabomishIM/Sources/Prefs.swift`
- `YabomishIM/Sources/Shared/InputEngine.swift`
- `YabomishIM/Sources/Shared/AIConfigValidation.swift`
- `YabomishIM/Sources/Shared/CommaCommandRunner.swift`
- `YabomishIM/Sources/Shared/CommaCommandHelp.swift`
- `YabomishIM/Sources/YabomishInputController.swift`
- `YabomishIM/Tests/main.swift`
- `YabomishIM/Tests/MockEngineDelegate.swift`
- `YabomishPrefs/Sources/PrefsStore.swift`
- `YabomishPrefs/Sources/InputTab.swift`
- `YabomishPrefs/Sources/ContentView.swift`
- `YabomishPrefs/Resources/help.md`
- `yabomish.sh`
- `tools/release.sh`
- `tools/gen_prefs_table.py`
- `tools/test_skill_workflow.py`
- `tools/variant-matrix.yaml`
- `docs/settings-schema.json`（生成）
- `docs/settings-reference.md`（生成）
- `docs/usage.md`
- `README.md`
- `site/src/content/chapters/04-modes-and-commands.md`
- `site/src/content/chapters/07-shortcuts-and-extensions.md`
- `site/src/content/chapters/08-preferences.md`
- `skills/yabomish-settings/SKILL.md`
