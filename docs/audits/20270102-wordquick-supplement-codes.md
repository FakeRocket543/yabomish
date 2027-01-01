# 2027-01-02 報告：詞快拼補碼 HHHHT／HHHT（#95）

## 目標
在不改變預設的情況下，讓蝦米詞快拼可選用補碼排列：
- 4 字：`HHHH`（4 碼）→ `HHHHT`（5 碼：前 4 碼為各字首碼，第 5 碼為末字尾碼）
- 3 字：`HHH`（3 碼）→ `HHHT`（4 碼：前 3 碼為各字首碼，第 4 碼為末字尾碼）
- 2 字：維持固定 `HTHT`（4 碼）
- 預設仍為 `HHHH`／`HHH`；沿用既有 `wordQuickPattern`／`wordQuickPattern3` 偏好（schema 仍 100 鍵，不需新開關）。

## 量測（本機 `liu.cin`＋0.6.1-beta 合併表 559,152 詞；score 為詞頻加權覆蓋）
| 分組 | 現行 | 補碼 |
|---|---|---|
| 4字 `HHHH`→`HHHHT` | 66,398 碼、最大同碼 100、word top-1 82.20%、score top-1 96.80%、top-5 99.96% | 76,850 碼、最大同碼 **21**、word top-1 **95.14%**、score top-1 **98.75%**、top-5 **99.99%** |
| 3字 `HHH`→`HHHT` | 17,446 碼、最大同碼 227、word top-1 7.02%、score top-1 65.86%、top-5 91.52% | 131,678 碼、最大同碼 **74**（單獨）、word top-1 **53.02%**、score top-1 **89.26%**、top-5 **99.52%** |
| 合併表 | 199,808 碼、最大同碼 227 | **289,231 碼、最大同碼 80**（3字 HHHT 與 2字 HTHT 同為 4 碼混合撞碼）；score top-1 93.00%、top-5 99.72% |

註：表頭 `codes3/codes4/max3/max4` 改以**詞長（3字／4字詞）**分組，且 `max` 是該碼實際候選總數（含同碼的 2 字詞）；因此補碼表 max3=80 包含 2字 HTHT 與 3字 HHHT 的混合組，單看 3字 HHHT 為 74。

## 實作
- `WordQuickTable.swift`
  - `WordQuickPattern` 新增 `isValidForWord`／`normalizedForWord`：4字允許 4/5 碼、3字允許 3/4 碼；保留 `isValid(_:length:)` 舊精確驗證。
  - `WordQuickTable` 預設載入長度 `[3,4,5]`；`codeLength`／`codeLengths` 記錄**實際存在的碼長**（只有 3/4 的舊表仍回報 max=4，不影響舊表）；`codePrefixes` 自動包含 5 碼的 4 碼前綴。
  - `hasPrefix` 可用來延後 4 碼前綴的自動送字。
- `WordQuickGenerator.swift`
  - `validatedPattern` 接受 4字 4/5 碼、3字 3/4 碼、2字固定 4 碼；錯誤訊息例為 `HHHH 或 HHHHT`／`HHH 或 HHHT`。
  - `buildCode` 支援額外補碼：多出的位置套用到末字的 `H`（首碼）或 `T`（尾碼）。
  - 表頭／`WordQuickBuildResult` 的 `codes3/codes4/max3/max4` 改以詞長分組。
- `InputEngine`
  - 既有 `maxLen`、`_wordQuickHasPrefix`、`_wordQuickCandidates` 已依表實際最大長度（5）運作：4 碼前綴若同時是 5 碼的開頭會延後 auto-commit；4 碼可直接 Space 選第 1、5 碼完成後 VRSF/Space/候選窗操作；6 碼溢出會先送出目前候選再開始新碼。
  - 更新註解為 3–5 碼。
- Prefs UI／偏好
  - `Prefs.swift` snapshot、`Prefs+WordQuick.swift`、`PrefsStore+WordQuick.swift` 改用 `normalizedForWord`，避免輸入／載入 `HHHHT`／`HHHT` 被還原成預設。
  - `InputTab`：驗證允許 4/5、3/4 碼；表頭解析接受補碼 pattern；新增「快速帶入」按鈕（4字 HHHH／HHHHT、3字 HHH／HHHT）；更新說明、匯入訊息（3/4/5 字母）、撞碼提示提及補碼；pattern 不一致仍顯示橙色提示。
  - `WordQuickBuildSheet`：生成設定動態顯示各排列碼數，明示補碼例子。
  - `tools/gen_prefs_table.py` schema regex 更新 `^[HT]{4,5}$`／`^[HT]{3,4}$`，重產 `docs/settings-schema.json`、`docs/settings-reference.md`。
- `tools/build_word_quick.py`：`--pattern`／`--pattern3` 支援補碼、`build_code` 支援額外位置、統計改詞長分組，與 Swift 一致。
- 文件：`CHANGELOG.md`、`docs/usage.md`、`help.md`、`HelpTab.swift` 更新。

## 測試
- Swift unit tests 新增／更新：
  - `WordQuickPattern` 補碼驗證；`WordQuickTable` 5 碼載入、實際長度與前綴；`WordQuickGenerator` 小 fixture 補碼（HHHT／HHHHT、boost、header、lookup）；`InputEngine` 混合 3/4/5 碼：3碼前綴不提早送出、4碼 exact Space、5碼 VRSF/backspace 5→4/6碼溢出；schema 100 鍵與 CLI/skill 測試。
  - 預設 `./yabomish.sh test`：**1251 passed, 0 failed**（含 reviewer 回歸修正後新增測試）。
  - 真實資料 parity：**1286 passed, 0 failed**；預設表（559,152 詞／199,808 碼）與補碼表（289,231 碼、最大 80）皆與 Python 參考表 **byte-identical**。
- Build：`./yabomish.sh build full`、`./yabomish.sh build nano` 成功；`gen_prefs_table --check`、`bash -n`、`git diff --check` 通過。
- Prefs UI e2e（隔離 suite）：AX 按「4字補碼 HHHHT」「3字補碼 HHHT」→ prefs 值確認為 `HHHHT`／`HHHT`；Build sheet 顯示「4字：HHHHT（5碼）　3字：HHHT（4碼）」；按生成後顯示「559,152 詞／289,231 碼（最大同碼 3字 80、4字 21）」，表頭 `pattern=HHHHT pattern3=HHHT ... codes=289231 max_per_code=80 ... codes3=131678 codes4=76850 max3=80 max4=21`、0600；測試後已還原 dev 詞碼表。

## Self review／reviewer 修正
- 獨立 subagent reviewer 檢出並已修正：
  1. 5碼表 maxLen=5 時，4碼精確候選後多打一個不符的字母會停在 5碼無候選並清空，遺失先前候選與新字母 → 現在會先還原先前的 exact code／candidates 並送出第 1 候選，再以新字母重新組字（同時涵蓋 3碼後多打無效第 4 碼）。
  2. 4→5碼（或 3→4碼）前綴的延伸字母若是 v/r/s/f，會被 `handleVRSF` 當成選第 2–5 候選 → 新增 `_wordQuickExtendsOrCompletes` 判斷（前綴或完整碼），VRSF 讓位給字母延伸；`composing` 為空時不誤擋 bigram VRSF。
  3. 英文 marked prefix 回填 `adoptComposingCode` 原本上限只取 `cinTable.maxCodeLength`（4），拒絕 5 碼 → 改取 CIN 與 wordQuick 表最大碼長的較大值。
  4. 空白／全無效的詞碼表原本以 allowed [3,4,5] 回報 codeLength=5，可能讓空的表提高 maxLen → 空表 `codeLength=0/codeLengths=[]`，`reloadWordQuick` 拒絕空表。
- 新增回歸測試：4碼＋無效第5碼 commit/restart、VRSF 前綴讓位、5碼 handoff、空表拒絕、autoCommit=true 下 3→4 與 4→5 前綴延後送出。預設測試由 1227 增至 **1251 passed**；真實 parity **1286 passed** 仍 byte-identical。

## 已知限制／後續
- 表格由使用者自行選擇排列；預設不變，沒有新 schema 開關。
- 補碼模式表頭列變大、4字多 1 碼；混合 4/5 碼前綴 UX 已由既有 `hasPrefix` 與新增測試覆蓋，但輸入法實機打字仍建議後續 live 驗證。
- 預設表頭 `codes3/codes4/max3/max4` 數字含義改為詞長分組，屬本次刻意的統計修正，已在 CHANGELOG 註明。

## 延伸量測
- 4字第五碼 HHHHT 的詳細撞碼／重複率（殘餘重複率 19.84%、有重複候選詞比例 8.95%、最大同碼 21）見 `docs/audits/20270102-wordquick-fifth-code-collision-report.md`；重現腳本 `tools/wordquick_fifth_code_stats.py`。
