# God class 重構：Controller／InputEngine／FreqTracker

日期：2026-12-30
分支：`feat/apple-frameworks-poc-phase1`
基準：`43c3c49`（自定義翻譯指令審查修正後）

## 動機

前次檢視認定：

- `YabomishInputController`（6 檔 2,655 行）是主要 god class，extensions 只分檔、未分責任。
- `InputEngine`（1,233 行）同時負擔狀態機、查表、注音／拼音／同音字與 `,,` 指令派送。
- `FreqTracker`（668 行）同時做 SQLite、學習排序、查字歷史、遷移與 sync。
- `Prefs`／`PrefsStore` 為設定資料 facade，優先度較低。

本輪依上述優先序拆出協調器與 helper，不改使用者功能與指令語意。

## 重構結果

| 區域 | 重構前 | 重構後 | 責任分離 |
|---|---|---|---|
| Controller | `YabomishInputController*.swift` 6 檔 **2,655 行**（主體 1,415） | 主體 **1,278 行**＋AFM 269＋English adapter 168＋LLM 328；另抽 HUD 156／Clipboard 314／English 203 | 中央 HUD → `HUDToastPresenter`；翻譯／OCR → `ClipboardTranslationCoordinator`／`ClipboardOCRCoordinator`；英文聯想狀態與流程 → `EnglishSuggestionCoordinator` |
| InputEngine | `InputEngine.swift` **1,233 行** | **804 行**＋`CommaCommandDispatcher.swift` 360＋`ReverseLookupModes.swift` 492 | `,,` 派送與優先序 → `CommaCommandDispatcher`（host protocol）；注音／拼音／同音字狀態與查詢流程 → `ReverseLookupModes` |
| FreqTracker | `FreqTracker.swift` **668 行** | **377 行**＋`FreqStore.swift` 283＋`FreqSync.swift` 120 | SQLite schema／statements／查詢 → `FreqStore`；JSON 遷移與 syncFolder／iCloud → `FreqSync`；`FreqTracker` 保留佇列、快取、學習排序與公開 API |

### 保留／未動

- `Prefs.swift`／`PrefsStore.swift` 依建議列為低優先，本輪未拆；屬設定資料 facade，不是邏輯 god object。
- Controller 仍保留 key routing、session/policy、候選窗委派、AFM／LLM extensions；本輪先縮小主要區塊，AFM／LLM 可作為下一輪協調器拆分。
- `CandidatePanel`（1,142 行）判為大而集中的 UI 元件，非主要 god class，未動。

## 實作細節

### Controller 協調器

- `HUDToastPresenter.swift`：擁有模式提示／拆碼提示兩個 HUD 槽位、字體／描邊／透明度與淡出生命週期；controller 保留 `showModeToast`／`showModeHint`／`showCodeHintToast` 薄封裝，讓既有覆寫與 e2e 相容。
- `ClipboardActionCoordinators.swift`：
  - `ClipboardTranslationCoordinator`：驗證、來源偵測、`TranslationSession` 呼叫、request token／session generation、焦點／剪貼簿變更 fallback。
  - `ClipboardOCRCoordinator`：圖片快照、Vision OCR、簡繁／台灣用語轉換、request token 與 fallback。
  - `ClipboardActionHost` 提供 client、composing、active session、toast、paste 最小介面；completion 以 weak host 避免強持有 controller。
- `EnglishSuggestionCoordinator.swift`：擁有前綴、候選、lastCommittedWord、UserEnglishDict（維持 lazy）與英文候選流程；`YabomishInputController+EnglishSuggest.swift` 縮成 proxy／session helpers（`engPrefix`、`transitionEnglishMode` 等維持相容）。
- 刪除 `YabomishInputController+Translation.swift` 與 `YabomishInputController+OCR.swift`。

### InputEngine 協調器

- `CommaCommandDispatcher.swift`：持有 `CommaCommandHost`；搬移整個 `,,` 派送分支、`dispatchExecutableEntry`、所有指令優先序與 toast 文案；`InputEngine._dispatchCommaCommand()` 只剩 buffer 清理與轉交。
- `ReverseLookupModes.swift`：擁有 `sameSound`／`zhuyin`／`pinyin` 模式旗標與查詢 buffer，透過 `ReverseLookupModeHost` 操作共用 composing／candidate 狀態；`#if !MINIMAL` 內提供完整實作，MINIMAL 提供同介面 stub（nano 契約本來就無注音／拼音／同音字模式；MINIMAL 下 `switchToMode("zh"/"to")` 為 no-op，已記錄為預期契約差異）。
- `InputEngine` 保留公開 API、狀態鎖與 commit/candidate 管線；`switchToMode` 及 zhuyin/pinyin/same-sound 入口委派 helper。

### FreqTracker 儲存拆層

- `FreqStore.swift`：SQLite 連線、WAL／NORMAL／busy_timeout、schema、prepared statements、批次 flush、decay/prune SQL、pinned、lookup history、export 資料查詢。
- `FreqSync.swift`：JSONStorage、legacy `freq.json` migration（含 `.bak`）、單調 lookup 合併、macOS `syncFolder` 匯入／匯出、iOS iCloud 匯入。
- `FreqTracker.swift`：背景佇列與 30 秒 idle rebuild、cacheLock、頻率／bigram／trigram 記錄、排序與 bigramBoost、pinned UI cache、lookup API、reset/decay/flush/deferredMerge；公開 API 全數保留。

## 自我審查（review findings）與修正

兩位 reviewer subagents 分別比對 controller 與 engine/storage 對 HEAD 的語意差異，發現並修正：

| 發現 | 處理 |
|---|---|
| `run_panel_e2e.sh` 的 EXCLUDE 跟不上新 coordinator，且 `ModeIndicatorUI` 也間接引用 controller，panel e2e 無法編譯 | 同步 `run_tests.sh` 與 `run_panel_e2e.sh` 的 EXCLUDE 清單；panel e2e 可編譯（既有 2 個螢幕幾何斷言仍 pre-existing 失敗） |
| `EnglishSuggestionCoordinator.userDict` 改成 stored property 後，每次建立 controller 都同步讀取磁碟 | 改回 `lazy var`，維持原本只有實際使用英文聯想才初始化 |
| `TranslationSupport` 註解仍指向已刪除的 `YabomishInputController+Translation.swift`；variant matrix 漏列新檔案 | 更新註解與 `tools/variant-matrix.yaml` compile units（含 FreqStore／FreqSync／HUDToastPresenter／coordinator／dispatcher／reverse lookup） |
| `ClipboardOCRCoordinator` 在非 macOS 也先 bump request token | 將 token 遞增移入 `#if os(macOS)` |
| `CommaCommandDispatcher`／`ReverseLookupModes` 含 `#if MINIMAL` 但未列於 variant matrix，造成野守衛 | 補入 input-modes／zhuyin／pinyin／same-sound／afm／llm／comma-commands 對應 compile units |
| MINIMAL 下 zhuyin/pinyin/same-sound API 由原本可編譯但不可達改為 stub／no-op | 符合 nano 變體契約（matrix 標 nano: out）；記錄為預期行為差異，正常 stable/dev 無影響 |

## 驗證

- `./yabomish.sh test`：**842 passed, 0 failed**（含 CLI 22、skill workflow 6）
- `./yabomish.sh build full`：成功
- `./yabomish.sh build nano`：成功（MINIMAL stub 與排除清單通過）
- `ruby tools/check-variant-matrix.rb`：**38 rows 無漂移**
- `python3 tools/gen_prefs_table.py --check`：85 鍵同步
- `bash YabomishIM/Tests/run_panel_e2e.sh`：可編譯；**33 passed, 2 failed**（兩個 fixedOverride 幾何斷言為本機主螢幕 visibleFrame 的既有環境假設，重構未改 CandidatePanel）
- 隔離 controller E18 harness（乾淨 `composingCodeCase=lower`）：**23 passed, 0 failed**
- 整支 `tools/e2e/main.swift`：先前執行 105 passed / 15 failed，失敗集中在既有 E13／E14／E15 UI／環境段與 E17f5 Caps 狀態；E18a0／E18c3 曾因前次測試殘留 `composingCodeCase=upper` 而誤報，隔離 E18 已確認全綠；另一次執行在既有 E15 UI 段 abort（與先前 audit 記載一致）
- `git diff --check`：通過

## 風險與後續

1. Controller 主體仍 1,278 行，AFM（269 行）與 LLM（328 行）仍是 controller extensions；下一輪可再把兩者抽成 coordinator（保持 delegate 介面公開）。
2. `Prefs`／`PrefsStore` 仍是設定鍵 facade，若要做領域拆分需同步 schema generation，屬低優先。
3. 本次為行為保持重構，未新增功能；DMG／安裝／push 仍待指示。
