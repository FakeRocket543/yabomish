# 組字字碼大小寫＋英文 Caps Lock HUD — 實作與驗證報告

日期：2026-12-28
範圍：GitHub issue #49（中文組字字碼大小寫）＋使用者追加的英文大小寫提示；Ralph mode（研究 → 實作 → 自審 → 修正 → 重測 → 報告）。

## 1. 需求與研究結論

### Issue #49：中文組字字碼大小寫

- 需求：偏好設定新增「組字字碼大小寫」小寫 `abc`（預設）／大寫 `ABC`，只改中文組字顯示，不影響輸入、選字、查表、中英切換。
- 現況有兩個實際顯示點：
  - 游標模式：controller 用 IMK marked text（底線組字）顯示 `engine.composing`。
  - 固定模式：`CandidatePanel.rebuildFixedLabel()` 以 `[composingText]` 顯示。
- 內部 `InputEngine._composing` 必須保持原始小寫（查表、wildcard、`PIN:`、`,,` 指令、字頻學習都依賴它）。
- 英文組字走另一條路（`engPrefix` / `setMarkedText`），必須保留使用者實際輸入的大小寫，不可套用中文偏好。

### 英文大小寫切換提示

- 目前中央 HUD 只在中英模式切換與切入時顯示 `A`；Caps Lock 只在 `englishToggleKey=shift/none` 時是大寫鎖定，`capslock/both` 時 Caps Lock 是中英切換鍵並會被 `forceOff`。
- 既有不一致：UI 文件把 `showActivateToast` 稱為「顯示模式提示」，但實際只擋切入提示；`InputEngine` 的模式切換 toast 走 `engineDidShowToast` 完全沒被擋。
- 設計決定：
  - 中文組字字碼與英文大小寫提示**分開**，不共用設定。
  - 英文 Caps Lock HUD 只做英文模式、且 Caps Lock 真正控制大小寫（`!capsLockToggles`）時的狀態變化提示：開 → `ABC`、關 → `abc`。
  - Shift 暫時大寫不彈 HUD（Shift 亦用於標點／暫時英文，會過度干擾）。
  - Caps Lock 被設為中英切換鍵時不顯示 `abc/ABC`（此時大寫由 Shift＋字母）。
  - `showActivateToast` 統一 gating 切入提示、模式切換／特殊模式進出（新 delegate channel `engineDidShowModeHint`）與 Caps 大小寫提示；指令回饋／錯誤訊息仍走 `engineDidShowToast`，不受影響。

## 2. 實作內容

### 新增純函式（可測）

- `YabomishIM/Sources/Shared/ComposingCodeDisplay.swift`
  - `normalizedPref`：僅接受 `lower`／`upper`，異常回落 `lower`。
  - `display(_:pref:)`：只對純英數＋`*` 的組字字碼轉大寫（CIN、wildcard、拼音含聲調數字）；`,,` 指令、`PIN:`、注音與同音字括號等混合字串原樣保留。
- `YabomishIM/Sources/Shared/EnglishCaseHint.swift`
  - 英文 HUD 文字 `ABC`／`abc` 與是否應發出的純判定（英文模式、非切換鍵、狀態確實改變、nil 首事件視為變化）。

### 偏好管線

- `YabomishIM/Sources/Prefs.swift`
  - `Snapshot.composingCodeCase`、`loadSnapshot()` 白名單正規化、`YabomishPrefs.composingCodeCase` setter/getter、legacy migration 清單。
- `YabomishPrefs/Sources/PrefsStore.swift`
  - `composingCodeCase` `@Observable` 存取器（正規化、`postChange()`）。
- `docs/settings-reference.md` 由 `tools/gen_prefs_table.py` 重生：78 鍵；新增 `composingCodeCase` 與 `showActivateToast` 註記。

### 顯示層

- `YabomishIM/Sources/YabomishInputController.swift`
  - `engineDidUpdateComposing`：marked text 與 selection offset 使用顯示字串，`engine.composing` 不變。
  - `showModeHint`：模式提示統一閘門（`!isDeactivating && showActivateToast`）。
  - `engineDidShowModeHint`：接 `InputEngine` 模式切換提示。
  - `handleNewEngineFlagsChanged`：Caps Lock 狀態追蹤與 HUD；forceOff 後重新校準快取。
  - `syncCapsLockCaseState`：activation／`setValue`／toggle 時以 IOHID 實際狀態校準（避免在其他 app 翻轉 Caps Lock 後快取失準）；安全輸入攔截期間仍更新 Caps 快取。
- `YabomishIM/Sources/YabomishInputController+EnglishSuggest.swift`
  - `newEngineLastCapsLockOn` associated property；`toggleEnglishModeAndIcon` 後校準 Caps 快取。
- `YabomishIM/Sources/CandidatePanel.swift`
  - 固定窗 `[composing]` 前綴套用 `ComposingCodeDisplay`；`englishContentActive` 時保留 `engPrefix` 原始大小寫。
- `YabomishIM/Sources/Shared/InputEngine.swift`
  - 新增 `engineDidShowModeHint`（protocol 預設轉呼叫 `engineDidShowToast` 維持相容）。
  - 模式切換、特殊模式進出、`switchToMode`、`,,TO` 進出、`,,ZH`、`,,PYS/PYT`、Enter／選字自動退出等改走 mode-hint channel；指令錯誤／狀態回饋維持 `engineDidShowToast`。

### 設定 UI

- `YabomishPrefs/Sources/CandidateTab.swift`
  - 「組字顯示」區段：`字碼大小寫` segmented（小寫 abc／大寫 ABC）＋即時預覽 `abc / [abc]`（大寫時 `ABC / [ABC]`，底線示範 marked text），不依賴目前選字窗模式。
  - 固定窗預覽前綴同步反映大小寫。
- `YabomishPrefs/Sources/ToastTab.swift`
  - 「模式提示」區段與說明更新（模式切換、特殊模式進出、Caps 大小寫、切入提示；指令回饋不受影響）。
- `YabomishPrefs/Sources/ContentView.swift`
  - 搜尋索引新增「組字字碼大小寫」並更新模式提示關鍵字。

### 文件／契約

- README、CHANGELOG `[0.5.5-beta.3]`、`docs/usage.md`、`YabomishPrefs/Resources/help.md`（兩則情境 FAQ、78 鍵）、`skills/yabomish-settings/SKILL.md`（78 鍵與常見鍵對照）。
- 網站：第 3 章（固定窗 `[ABC]`）、第 4 章（模式提示＋Caps HUD 規則）、第 8 章（候選窗組字顯示、模式提示開關）。
- `tools/variant-matrix.yaml`：`candidate-panel` 加 `composingCodeCase`／`ComposingCodeDisplay`；`activate-toast` 更新為模式提示／切入提示＋`EnglishCaseHint`。
- `tools/gen_prefs_table.py`：候選窗分組前綴與兩鍵註記。

## 3. 自審（Ralph loop）

第一輪實作後由 reviewer subagent 對 diff 做唯讀審查，發現並已修正：

1. `,,TO` 進入同音字模式仍走 `engineDidShowToast`，不受模式提示開關控制 → 改走 `engineDidShowModeHint`，並補單元測試與 controller e2e。
2. Caps Lock 被設為中英切換鍵時，`toggleEnglishModeAndIcon()` 先校準快取（硬體 true）再 `forceOff()`，之後改回 `shift/none` 首次 Caps ON 可能被誤判重複 → `capsLockToggles` 分支結尾補 `syncCapsLockCaseState()`，並以 e2e 重現（E17f3–f5）。
3. 安全輸入提前 return 時未更新 Caps 快取，密碼欄離開後首次提示可能遺失 → secure 分支補更新 `newEngineLastCapsLockOn`。
4. 網站第 4 章「或同時按 Shift 暫時大寫則不顯示」語意混淆 → 改寫為：Caps 被設為中英切換鍵時不顯示、改用 Shift 暫時大寫時不會觸發提示。
5. 游標模式沒有即時預覽顯示字碼大小寫 → 「組字顯示」區段內加 inline 預覽 `abc / [abc]`（大寫時 `ABC / [ABC]`），兩種選字窗模式都看得到。
6. 測試缺口：補 `englishToggleKey=none` HUD、`capslock` 抑制、forceOff 後快取校準、`,,TO` gating 與 controller 端模式提示開關案例。

第二輪自身檢查另修正：Caps 快取在 activation／`setValue`／toggle 時的系統狀態校準、`docs/settings-reference.md` 預設值解析格式（避免 `lower` 正規化程式碼被 generator 當成預設字串）以及設定頁縮排。

## 4. 驗證結果

| 檢查 | 結果 |
|---|---|
| Headless 回歸 `./yabomish.sh test` | **472 passed, 0 failed**（新增 `ComposingCodeDisplay`、`EnglishCaseHint`、prefs 正規化、mode-hint channel、`,,TO` gating） |
| Controller 功能 e2e（E16/E17，隔離 full e2e 既有 E15 環境問題） | **23 passed, 0 failed**（marked text／固定窗前綴大小寫、內部 composing 不變、英文 engPrefix 不變、Caps ON/OFF、去重、Shift 不提示、中文不提示、none／capslock 分支、forceOff 快取、模式提示開關 gating、`,,TO`） |
| CandidatePanel GUI e2e `YabomishIM/Tests/run_panel_e2e.sh` | **35 passed, 0 failed** |
| 變體編譯 | `YABOMISH_DEV=1 ./yabomish.sh build min` 通過；`... build full` 通過 |
| 設定 UI 視覺檢查 | 實際啟動建置版 `YabomishPrefs.app -page 7` 截圖確認「組字顯示／字碼大小寫」與 `abc / [abc]` 預覽；`-page 8` 確認「模式提示」頁文案 |
| 網站建置 | `cd site && npm run build` 通過（13 pages） |
| 設定參考 | `python3 tools/gen_prefs_table.py --check` → 78 鍵同步 |
| Variant 契約 | `ruby tools/check-variant-matrix.rb` → 34 rows、無漂移 |
| Diff 檢查 | `git diff --check` 通過 |

### 已知／不在本次範圍

- 直接把 `tools/e2e/main.swift` 全支跑完時，本機環境在既有 E13/E14/E15 區段有 pre-existing 失敗（首次 baseline 62 passed／12 failed；後續一次在 E15d 因既有 UI 環境狀態 crash），與本次 E16/E17 無關；本次功能以隔離 E16/E17 harness 驗證全綠，且 `run_panel_e2e.sh` 35/35 綠。
- beta.3 候選 DMG 已於本機安裝，實機打字 `ab` 驗證小寫 `ab`／大寫 `AB`，使用者驗收 OK；正式 DMG 由 `CHANGELOG.md` 的公證／staple／pre-release 流程發佈。
- `docs/usage.md`、README、CHANGELOG、網站第 3／4／8 章、`help.md`、`skills/yabomish-settings` 與 `docs/settings-reference.md` 已同步更新設定程式運作邏輯（共用 UserDefaults、`postChange()`／`prefsChanged`、灰階依賴與執行期模式提示閘門的差異）。
- Caps Lock 大小寫提示依附系統 `flagsChanged` 與 IOHID 狀態；若 IOHID 不可用，快取退回 nil（下一個 Caps 事件仍會提示），不影響打字。
