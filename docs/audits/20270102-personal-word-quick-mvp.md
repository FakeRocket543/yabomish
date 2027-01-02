# 2027-01-02 #83 MVP：詞快拼個人優先詞庫（本機文件語料／既有同碼重排）

## 範圍（MVP）
- 只做「既有詞快拼候選同碼重排＋本機個人表＋hold-out 評估」，**不生成新詞、不改碼、不上傳、不改原字表**。
- 本地文件支援 `.md`／`.txt`／`.html`／`.docx`；全程 stdlib Python（無外部依賴）。
- 個人表 `word_quick_personal.tsv`（`<code>\t<word>\t<personalScore>`）由本機產生，0600、原子寫入、不進 repo；原 `word_quick.tsv` 保持不變。

## 新增／修改
- `YabomishIM/Sources/Shared/WordQuickPersonalTable.swift`
  - 安全 TSV loader：bytes/lines/entries/per-code/word-length caps；只接受 3–5 碼 ASCII code、有限非負分數；invalid rows 略過；全 invalid/缺檔回 nil。
  - 每 code 以最大 personal score 正規化（0…1）；`rerank(candidates:forCode:lambda:)`：
  `score = (n - baseIndex)/n + lambda × personalBoost`，穩定 tie 保留原順序；只重排原候選，決不新增／移除詞；lambda 0 或無個人資料時原序。Generator CLI 固定 lambda=1.0 與 runtime 一致（不提供會與 runtime 脫節的 lambda 參數）。
- `YabomishIM/Sources/Shared/WordQuickRuntime.swift`
  - 持有 optional personal table；`setPersonal(_:)`；`clearTable` 一併清除；`candidates(for:isEnglishMode:)` 對 base table 候選套 personal rerank。
- `YabomishIM/Sources/Shared/InputEngine+Candidates.swift`
  - `reloadWordQuick(enabled:tablePath:)` 預設讀 `sharedDir/word_quick_personal.tsv`；新增 testable `reloadWordQuick(enabled:tablePath:personalPath:)`；缺檔／invalid personal 清空 boost 但不影響 base word quick；disabled 清 personal。
  - Personal 表以 `fileSignature` 快取（與 base table 同模式），reload/activation/prefs 通知不重複解析未變更的大 TSV。
  - `AppConstants.hardenDirectory` 加入 `word_quick_personal.tsv`（0600）。
- `tools/build_word_quick_personal.py`
  - 讀現有 base `word_quick.tsv` 與使用者指定本機文件（file/dir；skips symlink、隱藏目錄、過大檔案；最多 500 docs；單檔 8MB）。
  - 文件擷取：md 除 markup、txt 直讀、html 以 HTMLParser 忽略 script/style、docx 讀 zip `word/document.xml`（解 XML 文字）。
  - 以 bounded sliding window 統計**既有 base 表詞**出現次數（無 O(全文×全詞表)）；輸出只含實際出現詞的 `code\tword\tcount`。
  - 輸出原子 temp+replace + chmod 0600；拒輸出覆蓋 base table；不網路／不執行外部命令。
  - Hold-out：`--holdout-fraction` 以共用的 `_split_lines` 將各文件非空行前段訓練、末段 hold-out（含 2 行文件 cut clamp 防訓練資料洩漏）；只以訓練權重 rerank，輸出 top-1／top-5 before／after、selection rate；不用 F1。
- 資源／安全界線（依 `PersonalCorpusReviewer` findings 修正）：
  - Builder 對齊 Swift loader caps（entries 50k／lines 100k／bytes 8MB／per-code 256），超限回 `table_too_large`；文件總大小 64MB／擷取文字 10M chars 預算、逐文件增量計數、只迭代實際存在的詞長；不保留全部文件全文副本。
  - `--report-json` 與 `--out` 都走原子 0600 寫入，且拒與 table／out 路徑相同或 symlink 覆寫；檔案系統錯誤轉結構化 `PersonalError`；`--lambda` 移除（固定 1.0）。
  - `run_tests.sh` 已加入 `test_word_quick_personal.py`，預設 `./yabomish.sh test` 會跑。
- 測試：
  - `YabomishIM/Tests/test_word_quick_personal.swift`（Swift：正規化、rerank/ tie/ no-add、invalid loader、caps、runtime/engine reload personalPath 整合）。
  - `tools/test_word_quick_personal.py`（Python：md/html/docx/txt 擷取、script/style 忽略、hold-out 改善、0600、拒覆蓋 base、symlink skip）。

## 驗證
- `python3 tools/test_word_quick_personal.py -q`：**7 tests OK**（含 2 行 hold-out 防洩漏、report 0600／路徑碰撞）。
- `./yabomish.sh test`：**1557 passed, 0 failed**（run_tests.sh 同步執行 personal generator 7 tests）。
- `./yabomish.sh build full`／`build nano`：OK（reviewer findings 修正後重建）。
- 合成 hold-out fixture：base 候選 `[甲詞, 乙詞, 丙詞]`；訓練集多次 `乙詞`，holdout 出現 `乙詞`：rerank 前 top-1=0，rerank 後 top-1≥1，top-5 不下降。

## 尚未完成（#83 後續／#84）
- #83 尚未做：允許新增詞（需可轉碼）、Prefs／CLI UI 管理、個人表開關／清除、更多文件（Pages fallback）、實機大語料效能/記憶體 soak；issue #83 保持 open。
- #84 統一候選排序（single CandidateResolver、Tier 1 user shortcut vs Tier 2 builtin/plugin snippet、跨 provider pin、golden collision matrix）尚未實作；本 PR 只在 word quick 內層加入 personal boost，未更動 shortcut/snippet/pin 跨層優先權。下一步可先寫 #84 collision matrix golden tests，再抽 `CandidateItem`／`CandidateResolver`。
