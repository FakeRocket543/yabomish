# God class 第二輪拆分＋管理程式編排／分頁 review

日期：2026-12-30
分支：`feat/apple-frameworks-poc-phase1`
基準：`6fc2c47`（第一輪 controller／InputEngine／FreqTracker 拆分）

## 範圍

1. 拆完 `YabomishInputController` 剩餘的 AFM／LLM extensions，抽出 coordinator。
2. 拆 `Prefs.swift`（IM 偏好快取）與 `PrefsStore.swift`（管理程式 @Observable store）成領域檔案。
3. 管理程式 `YabomishPrefs` 全面 review：頁面路由、側邊欄編排、分頁、MINIMAL 差異、表單／無障礙／資料路徑。

## 拆分結果

| 區域 | 前 → 後 | 拆分 |
|---|---|---|
| Controller AFM/LLM | main 1,278 → 1,268；`+AFM.swift` 269→36 adapter；`+LLM.swift` 328→32 adapter | `AFMCompletionCoordinator.swift` 293（per-instance AFM 狀態、generation、補全／rearm／dismiss）；`LLMCommandCoordinator.swift` 334（`#if !MINIMAL` 整檔、LLM generation、prompt/preset/CLI/HTTP/agent） |
| IM Prefs | `Prefs.swift` **1,195 → 258** | `Prefs+Panel.swift` 278、`Prefs+SuggestionAFM.swift` 184、`Prefs+Mode.swift` 142、`Prefs+Migration.swift` 99、`Prefs+English.swift` 81、`Prefs+AI.swift` 65、`Prefs+Context.swift` 43、`Prefs+Translation.swift` 26；公開 API／預設值／migration／通知不變 |
| PrefsStore | `PrefsStore.swift` **568 → 98** | `PrefsStore+ModeToggles.swift` 135、`PrefsStore+PanelStyle.swift` 115、`PrefsStore+Suggestion.swift` 114、`PrefsStore+AI.swift` 65、`PrefsStore+TranslationContext.swift` 49、`PrefsStore+English.swift` 44；`@Observable` 包裝與所有鍵值不變 |

### 邊界與相容

- AFM host protocol：`engine`／`panel`／`engPrefix`／`isActiveSession`／`engineDidSuggest`；協調器不強持 controller，async ／計時 closure 以 weak 捕捉。
- LLM host protocol：`engineClient`／`showModeToast`／`engineDidShowToast`；整檔 `#if !MINIMAL`，nano 仍完全不含 LLM 網路／spawn 路徑。
- Controller 保留薄 adapter（`+AFM.swift`、`+LLM.swift`），讓 `InputEngineDelegate` 與既有呼叫端不改。
- Prefs 熱路徑以 `snapshotValue(_:)` 維持同一把 `snapshotLock`；`Snapshot` 與 `refreshSnapshot()` 僅 module 內可見。
- `PrefsStore.ud` 改 internal 供領域 extension 使用；`gen_prefs_table.py`、`check-variant-matrix.rb` 同步改抓 `Prefs+*.swift`、`PrefsStore+*.swift`。
- `shiftDigitOutput` 從 `PrefsStore` 的 `#if !MINIMAL` 移出（IM 端 nano 本來就消費），設定 schema 已重新產生（85 鍵）。

## 管理程式 review（layout／分頁）

Review 由 subagent 對 `YabomishPrefs/Sources` 全檔做唯讀審查，並以建置後 app 實際截圖（full 與 nano）核對。高信心 findings 與處理：

| # | Finding | 處理 |
|---|---|---|
| 1 | MINIMAL Help 仍展示 `,,TO`／`,,ZH`／`,,PYS`／`,,PYT`／七模式等已編譯剔除指令 | `HelpTab` guides 與命令表以 `#if !MINIMAL` 分岔；保留 nano 可用指令清單 |
| 2 | MINIMAL Input 頁露出同音多讀／自動退出與查字歷史（nano 無 producer） | `inputOptions` 排除兩項；查字歷史 DisclosureGroup 以 `#if !MINIMAL` 隱藏 |
| 3 | `shiftDigitOutput` 被關在 MINIMAL 外，但 nano IM 實際讀取 | `PrefsStore` 移出 guard、InputTab 顯示段取消 guard；schema 重生成 |
| 4 | 搜尋索引缺「系統翻譯」、AI 新分區名稱；關鍵字只做整串比對 | 補索引（系統翻譯、AI 來源／AI 指令／預設 API 連線／已存端點／一鍵指令／設定包、視覺效果）；查詢拆分多詞 AND |
| 5 | MINIMAL 搜尋仍命中頁內被隱藏的設定（Shift＋數字鍵、關聯圖、FAQ） | `SettingHit.fullOnly` 標記並在 MINIMAL 過濾；Shift＋數字鍵已改為 nano 可見故不標 |
| 6 | 初版把所有頁面的「模式提示」移到候選窗後，與 0.5.9 changelog 明載順序（切換後）及 Cmd+number 約定衝突 | **修正為保留文件記載順序**（`.toast=8` 仍在 `.switching` 後）；搜尋索引與 View 選單均跟 `PrefsPage.available` |
| 7 | 「複製語境」只帶名稱／圖示／新碼，建立時卻 snapshot 全域設定並強制 `t` 模式 | `ContextBar` 保留 template，只覆寫名稱／圖示／命令碼；真正新增才 snapshot 全域 |
| 8 | `ContextProfile` contexts 目錄與 snapshot suite 寫死 stable | 依 `prefsSuite`／bundle id 解析 Yabomish／YabomishDev／YabomishNano 與對應 suite |
| 9 | ToastTab 不隨外部 `prefsChanged` 重繪（右鍵關閉指示器後 stale） | `ToastTab` 讀 `store.generation` 觸發 observation 重繪 |
| 10 | IM `,,SG`／nano 選單開關未廣播 `prefsChanged` | 補 `YabomishPrefs.postPrefsChanged()` |
| 11 | 快捷碼儲存把所有註解搬到檔首、丟掉縮排註解 | 逐行重建：註解／空行／非快捷碼留在原位，只替換快捷碼列與附加新列 |
| 12 | 釘選排序 save/delete 讀即時輸入框而非查詢當時的碼 | 新增 `lookedUpCode`，save/delete 綁定查詢結果 |
| 13 | AI preset／endpoint 儲存前未建立 suite 目錄，首次寫入失敗 | 寫入前 `createDirectory(withIntermediateDirectories:)` |
| 14 | dev 詞庫查詢／詞庫筆數硬讀 stable `/Library/Input Methods/YabomishIM.app` | `PrefsStore.imResourcesCandidates` 依 variant 排序並支援 dev 使用者層安裝路徑 |
| 15 | `-page N` 在歡迎頁未掛載 mainView 時遺失，且 0.3s 延遲有 race | 移到 `ContentView` 根層 `applyInitialPage()`，歡迎頁結束後 selection 仍在；移除 main delay |
| 16 | 視覺效果說明宣稱搜尋欄／側邊欄會隨設定變化但實際沒有 | 文案改為實際受控表層（HUD、候選窗、語境膠囊） |
| 17 | `SegmentedRow` 的 Picker 無 accessible label | 加 `.accessibilityLabel(label)` |
| 18 | CandidateTab 手刻 ColorPicker／Toggle／Picker 無 accessible name | 逐一補 `.accessibilityLabel`（字色、描邊、中英樣式、英文字色／字體、固定窗透明度、對齊、碰撞迴避、左右手色） |
| 19 | DiffReview：`imResourcesCandidates` 把系統 `/Library` 排在 dev 使用者層安裝前，dev 仍讀 stable 語料 | 改為目前 variant 的 `~/Library/Input Methods` 優先，再退系統目錄與 bundle resources |
| 20 | DiffReview：nano 選單 `toggleAutoCommit` 廣播後 InputTab 未讀 generation，畫面仍 stale | `InputTab` 讀 `store.generation`，與 ToastTab 同模式 |

### 其他修正／保留

- 已修：About 語料來源欄位允許換行、MINIMAL credits 對齊實際資源、詞庫搜尋空結果提示、搜尋中停用 domain drop、Suggestion 重置按鈕文案改為「重置聯想策略與語料」、快捷碼文案由 2–4 碼統一為 4 碼。
- 保留為後續（非阻斷）：Help 搜尋未過濾 markdown 區塊／無「找不到」狀態；ShortcutTab 的 `List` 仍嵌在 `SettingsPage` 外層 `ScrollView`；Help 搜尋命中依賴頁面字串對照。已記錄於 review 輸出，未在本輪擴大改動。
- 管理程式 `PrefsPage` 仍維持文件記載順序；View 選單與側邊欄同一來源。

## Issue #67：一般聯想自動收起

使用者回報：打完一段文字跳到其他 app 後，最後一個字的非 AFM 一般聯想框會留在畫面上；希望有選項可定時消失。

- 沿用既有 `afmDisplayTimeout`（UI 標籤「建議顯示秒數」，預設 6 秒、0＝不清除），但把它從 AFM 子開關依賴中釋放：只要「聯想輸入」開啟即可調整，且同時套用一般聯想與 AFM。
- `YabomishInputController.suggestionPanelDidShow(composing:)` 在一般聯想（`engineDidSuggest`／純候選顯示）與英文 next-word 面板顯示後排程；組字中、AFM ghost（由 AFMCompletionCoordinator 自行計時）與 `suggestEnabled=false` 不排程。
- 計時到點前檢查同一 active session、面板仍可見、`engine.composing.isEmpty`、`engPrefix.isEmpty`、非 AFM ghost，才清除 engine 候選、重置英文聯想狀態並隱藏面板；不影響組字、注音／拼音／同音字候選。
- `engineDidUpdateCandidates([])`、`engineDidClearComposing()`、`deactivateServer` 取消計時；新面板顯示時重新排程。
- 設定 metadata：`afmDisplayTimeout` 的 `depends_on` 移除 `afmSuggest`，描述改為「聯想／AFM 建議顯示秒數」；schema／settings reference 重新產生。README、usage、help、CHANGELOG 同步。

## 驗證

- `./yabomish.sh test`：**842 passed, 0 failed**（`test_yabomishctl.py` 22 OK、`test_skill_workflow.py` 6 OK）
- `./yabomish.sh build full`：成功（含 YabomishIM 與 YabomishPrefs、App Intents metadata）
- `./yabomish.sh build nano`：成功（MINIMAL binary＋nano prefs）
- 管理程式 typecheck（full 與 `-DMINIMAL`）：`swiftc -typecheck` exit 0
- IM typecheck（full 與 `-DMINIMAL`，含 #67 timer）：exit 0
- `bash YabomishIM/Tests/run_panel_e2e.sh`：**35 passed, 0 failed**
- 隔離 controller E18 harness：**23 passed, 0 failed**
- 一般聯想 timeout harness（0.3 秒自動收起／0 秒不清除）：**6 passed, 0 failed**
- `python3 tools/gen_prefs_table.py --check`：85 鍵同步（含 `afmDisplayTimeout` 新 dependency）
- `ruby tools/check-variant-matrix.rb`：38 rows，無漂移
- 視覺檢查（建置後 app，修正後）：full `-prefsSuite com.yabomish.review -page 8` 顯示模式提示頁、側邊欄順序符合文件；nano `-page 0` 顯示輸入頁且不含聯想／詞庫／AI 頁、包含 Shift＋數字鍵、不含同音與查字歷史
- `git diff --check`：通過

## 後續建議

1. 管理程式 Help 搜尋過濾 markdown 與空結果狀態（P3 UX）。
2. 快捷碼「已建立」列表改扁平 VStack 或限高 scroll，避免 nested scroll。
3. AFM 仍為 nano runtime-gated（非編譯剔除）——依 variant-matrix 目前契約保留；若 nano 要進一步縮 binary 可另案 compile-time 剔除。
