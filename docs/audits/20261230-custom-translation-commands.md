# 自定義 `,,TR` 翻譯指令與設定程式管理

日期：2026-12-30
分支：`feat/apple-frameworks-poc-phase1`
相關 commit：`726101a`（Phase 1 Translation／OCR）、`5da023f`（初版自定義指令）、本報告所在 commit（review 修正）

## 範圍

在 Phase 1 的 `,,TR` 系統翻譯上新增使用者自定義指令別名，並提供設定程式 GUI：

- 設定 → 輸入 → **自定義翻譯指令**：每列是「`,,TR<別名>` → 目標語言」。
- 儲存於 UserDefaults `translationCustomCommands`（JSON 物件字串：`{"hk":"zh-Hant","ru":"ru"}`），設定程式存檔後呼叫 `postChange()` 廣播 `com.yabomish.prefsChanged`，IM 下次指令即時讀到新別名。
- 內建別名（`en`／`us`／`tw`／`cn`／`ja`…）不變；使用者別名優先於內建同名別名，設定頁會以橘色提示「會覆蓋內建 ,,TR…」。

## 規則與行為

- 別名：1–16 個 ASCII 英文字母（`,` 指令收集器只收到字母，因此不接受數字／符號）；比對不區分大小寫，儲存時正規化小寫。
- 上限 64 筆；重複（含大小寫不同）會被偵測，超出上限時 decoder 保留前 64 筆並回報問題，UI 直接阻擋儲存。
- 別名格式錯誤、重複或目標語言無效時，「儲存」停用並在列下顯示原因。
- 目標語言：
  - 常用 12 種語言可直接從 Picker 選擇，或選「自訂語言代碼…」後輸入 BCP-47 代碼（例如 `ru`、`it`、`en-GB`、`sr-Latn`）。
  - 驗證規則：主語言子標籤 2–8 個 ASCII 字母；後續子標籤 2–8 個英數；最多 8 段、總長 35；`zh` 裸語言碼拒絕；常見 `zh-HK`／`zh-MO` → `zh-Hant`、`zh-SG` → `zh-Hans`；大小寫會正規化（`en-gb` → `en-GB`、`sr-latn` → `sr-Latn`）。
  - 系統實際是否支援該語言對與是否已安裝語言包，仍由 macOS 26+ Translation framework 執行期判斷（`LanguageAvailability`），不會自動下載。
- 儲存在本機 UserDefaults，不自動上傳／下載；不使用網路。
- 設定程式開啟期間若收到外部 `prefsChanged`（例如 `tools/yabomishctl.py`），且目前沒有未儲存的編輯，會自動重讀 `translationCustomCommands`；若原值格式錯誤或非 canonical，畫面會視為 dirty，讓使用者可以直接儲存修正或清空，不會卡死。
- 翻譯執行流程維持既有 Phase 1 設計：`NLLanguageRecognizer` 偵測來源 → `LanguageAvailability`／`TranslationSession` → 寫入剪貼簿 + Cmd+V（PostEvent 未授權時 fallback `IMKTextInput.insertText`），焦點切換或組字中則把結果放剪貼簿並提示。

## 程式變更

- `YabomishIM/Sources/Shared/TranslationSupport.swift`
  - 新增 `normalizedAlias`、`decodeCustomCommands`、`encodeCustomCommands`、`customCommands` JSON 規則、`normalizedResolvedTarget`、`canonicalLanguageTag`、`sameLanguage`。
  - 強化 BCP-47-ish 驗證與大小寫正規化；`commandTarget(for:customCommands:)` 先查使用者別名。
  - `normalizedResolvedTarget` 保留自訂 BCP-47 目標，不再把未知但合法的標籤折回 `zh-Hant`。
  - `sameLanguage` 支援地區後綴（`en`＝`en-US`）、中文 script 後綴、非中文 script 區分（`sr-Latn` ≠ `sr-Cyrl`）。
- `YabomishIM/Sources/Shared/InputEngine.swift`
  - `,,TR<suffix>` 解析帶入 `translationCustomCommands`；未知目標 toast 指引設定位置。
- `YabomishIM/Sources/YabomishInputController+Translation.swift`
  - 請求前以 `normalizedResolvedTarget` 保留自訂目標；同語言檢查改用 `sameLanguage`。
- `YabomishIM/Sources/Prefs.swift`
  - Snapshot 新增 `translationCustomCommands`（String，預設 `""`）與 static accessor；寫入後刷新快照。
- `YabomishPrefs/Sources/PrefsStore.swift`
  - 新增 `translationCustomCommands` getter/setter（空字串移除 key、postChange）。
  - `generation`／`prefsChanged` observer 移到 `#if !MINIMAL` 外，讓 nano 也能同步外部設定變更；`domainStates` 重清仍只在非 MINIMAL。
- `YabomishPrefs/Sources/TranslationCommandsSection.swift`（新增）
  - 自定義翻譯指令編輯器：常用語言 Picker＋「自訂語言代碼…」TextField、別名驗證、重複／覆蓋提示、上限提示、儲存、損壞設定修正、外部變更重讀。
- `YabomishPrefs/Sources/InputTab.swift`、`ContentView.swift`
  - 輸入分頁嵌入區塊；設定搜尋加入「自定義翻譯指令」。
- `tools/gen_prefs_table.py`、`docs/settings-reference.md`、`docs/settings-schema.json`
  - 設定鍵由 84 增至 85；`translationCustomCommands` 標記 `validate: translation_custom_commands`。
- `tools/yabomishctl.py`、`tools/test_yabomishctl.py`
  - 新增與 Swift 一致的別名／BCP-47／上限／重複驗證；CLI 測試覆蓋。
- `tools/test_skill_workflow.py`、`tools/variant-matrix.yaml`、`skills/yabomish-settings/SKILL.md`
  - 85 鍵斷言與翻譯別名文件更新。
- `README.md`、`docs/usage.md`、`YabomishPrefs/Resources/help.md`、`site/src/content/chapters/04/07/08`
  - 補上語言後綴、自定義指令、OCR 與 85 鍵說明。
- `CHANGELOG.md`
  - 新增 `[Unreleased]`，收錄 Phase 1 Translation／OCR 與自定義翻譯指令。

## 自我審查（review findings）與修正

| 發現 | 處理 |
|---|---|
| 設定程式原本只有 12 種常用語言的 Picker，無法從 UI 建立自訂 BCP-47 目標（與文件承諾不符） | 新增「自訂語言代碼…」選項與 TextField；驗證沿用 `TranslationSupport` 規則；既有自訂值可正常載入編輯 |
| 64 筆上限在 UI／encoder／decoder 不一致，超量會讓全部自訂指令失效或覆寫遺失 | UI 計數錯誤阻擋儲存；encoder 與 decoder 一致截取前 64 筆並回報；CLI 驗證同一上限 |
| 損壞的 JSON／無效條目會讓編輯器無法儲存修正，載入錯誤狀態也不清除 | `savedCanonical` 保留原始非 canonical 值，讓儲存可清空／修正；編輯即清除舊狀態；儲存後可復原 |
| 開啟設定視窗時外部修改 `translationCustomCommands` 不更新，可能被舊畫面覆寫 | 補 `store.generation` 觀察，非 dirty 且 store 值不同時重讀；nano 也啟用 prefsChanged observer |
| BCP-47 驗證過鬆（`h1`、`ab-c`）且 CLI 只驗 JSON object | Swift 與 CLI 同步強化：主語言 2–8 字母、子標籤 2–8 英數、總長 35、別名 1–16 字母、上限 64、重複檢查、`zh` 裸碼拒絕 |
| `sameLanguage` 對 `zh-HK`／`zh-MO`／`zh-SG` 與非中文 script 變體判斷不精確 | 新增常見中文地區 alias；非中文比對 script 子標籤（`sr-Latn` ≠ `sr-Cyrl`） |
| 目標大小寫（`EN`、`en-gb`）造成 Picker 選取空白或立即 dirty | decode／encode 走 `normalizedResolvedTarget` 與 canonical casing；Picker 以 canonical curated code 對應 |
| 未知目標 toast 只列內建別名 | 補上自訂別名請到「設定 → 輸入」的指引 |
| 自訂目標欄位缺少無障礙標籤 | 別名、目標 Picker、自訂代碼 TextField、刪除按鈕都補 `accessibilityLabel` |

## 驗證

| 檢查 | 結果 |
|---|---|
| `./yabomish.sh test` | **842 passed, 0 failed**（含 translation 單元、`InputEngine` dispatch、CLI 22 tests、skill workflow 6 tests） |
| `./yabomish.sh build full` | 成功；`YabomishPrefs.app` 與 `YabomishIM.appbuild` 編譯、簽章、App Intents metadata 產生成功 |
| `./yabomish.sh build nano` | 成功；MINIMAL prefs 也編過（含 `PrefsStore.generation` 共用化與新 UI 區塊） |
| `python3 tools/gen_prefs_table.py --check` | 通過（85 鍵，reference／schema 同步） |
| `ruby tools/check-variant-matrix.rb` | 38 rows，無漂移 |
| `python3 tools/test_yabomishctl.py` | 22 tests OK（順序執行；並行跑兩個 CLI test 會競爭 broadcast observer，屬既有測試競態） |
| `python3 tools/test_skill_workflow.py` | 6 tests OK |
| `cd site && npm run build` | 13 pages，成功 |
| `git diff --check`、`bash -n yabomish.sh tools/release.sh` | 通過 |
| 實機 UI | 以獨立 suite 匯入 `{"hk":"zh-Hant","ru":"ru","engb":"en-GB"}` 啟動建置後的 `YabomishPrefs.app`，Input 頁可見「自定義翻譯指令」區塊（自動捲動受桌面焦點影響，未完成逐欄互動） |
| CLI 設定 round-trip | `yabomishctl.py set translationCustomCommands '{"hk":"zh-Hant","ru":"ru"}' --suite dev` → `get` 讀回 → `set ... null` 清除成功 |

## 已知限制

1. 目標語言只做結構／常用清單驗證；是否為 macOS Translation 實際支援且已安裝的語言包，需執行 `,,TR` 時由系統判定。
2. UI 常用語言選單維持 12 種；其他語言可用「自訂語言代碼…」輸入，或在 JSON／CLI 維護。
3. 別名只接受英文字母（1–16），最多 64 筆；同名別名會覆蓋內建，沒有提示確認，只以列下橘字標示。
4. 未改動 `,,TR` 的貼上策略（仍以剪貼簿 + Cmd+V 為主，必要時 fallback 直接插入）。
5. 本輪未打包 DMG、未安裝、未 push／公證／發佈 pre-release。
