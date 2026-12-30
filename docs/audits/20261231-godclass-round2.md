# God class 第三輪重構：CandidatePanel 與 controller 分層

日期：2026-12-31  
分支：`refactor/godclass-round2`（base：`feat/sound-effects` / `e32aff5`）

## 背景

第二輪結束後，點名剩下的兩個大型 god class：

- `YabomishInputController.swift`：1,319 行、47 方法，仍同時處理 IMK 事件、secure input、模式切換、注音/拼音路由、候選窗、engine delegate、貼上與 session。
- `CandidatePanel.swift`：1,142 行、176 個 stored properties、44 方法，混合游標/固定雙模式、外觀、accessibility、拖曳、右鍵選單與版面計算。

本輪目標：**零使用者可見行為變更**，縮小主檔並把責任拆到獨立檔案/協調器；保留既有 public/internal API（含相容入口）。

## 變更

### CandidatePanel：1,142 → 6 個專責檔

| 檔案 | 行數 | 責任 |
|---|---:|---|
| `CandidatePanel.swift` | 376 | stored state、singleton/init/deinit、公開 API、模式切換入口 |
| `CandidatePanelStyle.swift` | 110 | 字體/屬性快取、文字色、背景層建立 |
| `CandidatePanel+Appearance.swift` | 127 | `applySurface`、拇指提示、accessibility、reduced-motion |
| `CandidatePanel+CursorLayout.swift` | 139 | 游標模式佈局、label 重建、游標定位 |
| `CandidatePanel+FixedLayout.swift` | 237 | 固定模式佈局、命中範圍、碰撞迴避與定位 |
| `CandidatePanel+Interaction.swift` | 192 | 滑鼠 hover/drag/click 與右鍵選單 |

### YabomishInputController：1,319 → 197 行主檔

| 檔案 | 行數 | 責任 |
|---|---:|---|
| `YabomishInputController.swift` | 197 | 宿主 stored state、IMK 生命週期入口、secure input/sound 閘、engine/client 存取與協調器組裝 |
| `YabomishInputController+SessionMode.swift` | 372 | activate/deactivate/setValue、選單、偏好程式啟動、輸入模式解析、CIN 匯入入口 |
| `YabomishInputController+KeyRouting.swift` | 5 | `InputKeyRoutingHost` adapter |
| `YabomishInputController+EngineDelegate.swift` | 89 | `InputEngineDelegate` 薄轉送與 event handler host adapter |
| `InputKeyMap.swift` | 50 | 實體 keyCode → QWERTY/注音/聲調/手別映射 |
| `InputKeyRouter.swift` | 430 | flagsChanged、英文/Shift、注音/拼音、特殊鍵/導航/VRSF/選字/標點/字母/數字全流程；持有 `lastKeyHand` |
| `InputCursorLocator.swift` | 24 | 候選窗游標/replacement rect 定位 |
| `InputEngineEventHandler.swift` | 304 | engine delegate 邏輯、候選窗顯示、貼上 fallback、聯想收起計時、`_lastOutputUnit` |

`YabomishInputController.queryCursorRect` 保留靜態相容入口；`suggestionPanelDidShow(cancelSuggestDismiss/resolveEnglishPanelFixed)` 仍在 controller 上可呼叫。所有既有設定鍵與音效/翻譯/AFM/LLM/English 行為保持不變。

### 測試／建置清單

- `YabomishIM/Tests/run_tests.sh`：排除新的 controller helper 檔（`InputKeyRouter`／`InputEngineEventHandler`／`InputCursorLocator`）。
- `YabomishIM/Tests/run_panel_e2e.sh`：同時排除上述 helper，並以 `Sources/CandidatePanel*.swift` 編入全部候選窗分層檔。
- `tools/variant-matrix.yaml`：更新 `core-input`、`candidate-panel`、`shortcut-custom`、`input-mode-policy`、`im-menu`、`panel-context-menu`、`llm-commands`、`activate-toast` 的 compile unit 與過時行號註記；matrix 維持 38 rows。
- `README.md` 與 `CHANGELOG.md` 同步更新架構樹與本輪重構紀錄。

## Review

由獨立 reviewer 對 diff、12 個新檔與 HEAD 原檔做 normalized 函式比對：

- 無 P0–P2 bug；moved function bodies、狀態歸屬、timer/weak capture、`#if MINIMAL` 區塊與 API 均保留。
- 修正 reviewer 指出的文件漂移：
  - `activate-toast` 補列 `InputKeyRouter.swift`／`InputEngineEventHandler.swift`
  - `shortcut-custom` 補列 `YabomishInputController+EnglishSuggest.swift`
  - `corpus-download` 更新 controller 行號註記到 `+SessionMode.swift`
- 保留 controller 的 `queryCursorRect` 靜態相容入口；移除 `CandidatePanel.swift` 未使用的 `QuartzCore` import。

## 驗證

| 檢查 | 結果 |
|---|---|
| `./yabomish.sh build full` | 通過（`0.5.16` build，110M） |
| `./yabomish.sh build nano` | 通過（2.5M） |
| `./yabomish.sh test` | **951 passed, 0 failed**；settings CLI 22 項初次因 distributed notification timeout 失敗，單獨重跑 22 項全 OK（環境瞬時） |
| `bash YabomishIM/Tests/run_panel_e2e.sh` | **33 passed, 2 failed**（鎖屏環境下 main screen visibleFrame 幾何假設，與 HEAD 相同：`fixedOverride=false`／全域 cursor 兩個 frame 斷言） |
| `ruby tools/check-variant-matrix.rb` | 38 rows、無漂移 |
| `python3 tools/gen_prefs_table.py --check` | 90 鍵同步 |
| `git diff --check` | 通過 |
| `bash -n yabomish.sh tools/release.sh` | 通過 |
| `cd site && npm run build` | 通過（13 pages；手冊部署於 push 後透過 GitHub Pages workflow） |

## 截圖／手冊稽核

- `docs/images/prefs-appearance.webp`、`images/prefs-appearance.webp`、`site/public/images/prefs-appearance.webp` 三份全像素一致（1840×1264），且已包含「打字機音效」「錯誤提示音」區塊。
- `README.md`、`docs/usage.md`、`site/src/content/chapters/08-preferences.md`、`10-faq.md`、App `help.md`/`HelpTab.swift`、`docs/licenses/sounds.md`、`NOTICE`、`CHANGELOG.md` 均已同步音效說明、來源與 CC0／SoundType MIT 標示；無 `bell.m4a`／行尾鈴殘留描述。
- 設定鍵 90、設定頁 full 14／nano 10、三處截圖目錄各 14 張；手冊建置與部署於 push 後處理。

## 剩餘觀察

- `YabomishInputController+SessionMode.swift` 仍有 372 行，因 activate/deactivate 綁定諸多共享狀態；目前是網域 extension，不再塞在主檔。
- `CandidatePanel` 仍是單一 NSPanel 物件（stored state 集中在主檔），但已被拆成 style/appearance/layout/interaction 專責檔；若未來要真正做到 object-level composition，需再引入獨立 layout/renderer 型別，屬於下一階段風險較高的重構。
