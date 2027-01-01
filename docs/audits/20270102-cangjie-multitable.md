# 2027-01-02 報告：多字表 Profile 與倉頡三代／五代／速成（#75／#78／PR #81 移植）

## 目標
將 PR #81（原基於 0.5.19 的分支）移植到 0.6.1-beta+main（已含 godclass 拆分 #104、詞快拼 #95/#97、校訂 #89 等），解決衝突後合併；不內建／不打包第三方字表。

## 移植內容
- 新增 `YabomishIM/Sources/Shared/CINTableProfile.swift`：
  - profiles：`boshiamy`（嘸蝦米，liu.cin／liu.bin）、`cangjie3`（倉頡三代）、`cangjie5`（倉頡五代）、`cangjieQuick`（倉頡速成）；各自獨立 `.cin`／`.bin` 路徑。
  - `active_cin_table.txt`（0600）記錄使用中字表；未知值 fallback 嘸蝦米。
  - `CINTableStorage.importCIN`：匯入到 profile 專屬路徑、0600、原子替換、清除專屬 `.bin`／cache；不覆蓋 `liu.cin`。
- `CINTable.swift`：
  - `reload()` 依 active profile 載入；新增 `load(profile:baseDir:includeExtras:)` 供測試／工具指定 profile。
  - `_maxCodeLength` 依實際字表碼長（1–5 碼、速成 2 碼）；空表保留 4 碼命令 fallback。
  - `tableID` 記錄來源；Cangjie profile 不套用 legacy 嘸蝦米 `tables/*.txt` 擴充表；`selKeys` 預設 1234567890。
- `CINImportCoordinator.swift`：提示／匯入訊息與 log 依 active profile 顯示；使用 `CINTableStorage.importCIN`。
- `InputEngine.swift`：`,,` 前綴入口不依賴字表最大碼長（空／短表仍可 enter command prefix）；與 #104 拆分後 `previous...` 快照相容。
- `Constants.swift`：hardenDirectory 加入 Cangjie 字表／bin／active_cin_table.txt（0600）與 word_quick.tsv。
- Prefs（移植到 #104 拆分後結構）：
  - `InputTab.swift`：輸入字表 GroupBox、使用中字表 Picker（嘸蝦米／倉頡三代／五代／速成，標示已匯入／未匯入）、依 active profile 匯入、狀態列；切換寫入 active 檔並送 reloadTables。
  - `PrefsFileImporter.swift`：profile-aware 匯入（.cin → profile 專屬路徑、清專屬 bin、驗證 %chardef、0600；.txt 仍 tables/）。
  - `help.md`／`docs/usage.md`／`ContentView` 搜尋關鍵字／`site` 文件更新。
- `tools/release.sh`／`yabomish.sh`：Prefs shared source 清單加入 `CINTableProfile.swift`。
- `CHANGELOG.md`：Unreleased 新增本功能條目（移植時以 main 為基準，不帶回舊 0.5.19 分支段落）。

## 衝突解決（cherry-pick 85e5731 → main 0.6.1-beta+）
- `CHANGELOG.md`：保留 main 全部 Unreleased 條目，新增多字表條目；不引入舊分支 CHANGELOG 段落。
- `Constants.swift`：合併 main 的 `word_quick.tsv` 與分支的 Cangjie 字表／bin／active 檔清單。
- `InputEngine.swift`：保留 #104 拆分後快照邏輯與 WordQuickRuntime，同時加入分支的 `,` command prefix 入口。
- `InputTab.swift`：保留 #104 拆分後結構（WordQuickSettingsSection、PrefsFileImporter、inputOptions），移植分支字表 Picker／狀態／切換；import 邏輯移入 PrefsFileImporter profile-aware API。
- 原 PR #81 的 `test_cangjie.swift`、`testCINTableProfileSelectionAndPaths` 等測試自動合併；Prefs compile 衝突以新結構修正。

## 驗證（本機）
- `./yabomish.sh test`：**1295 passed, 0 failed**（含 `test_cangjie.swift`：profile 路徑／0600、active 切換、Cangjie 載入隔離、1–5 碼 maxCodeLength、重碼候選、5 碼查詢、反查、wildcard、`,,` 命令）。
- `./yabomish.sh build full`、`./yabomish.sh build nano`：成功（full 110M、nano 2.7M）。
- Prefs UI e2e（重建 full app、隔離 suite）：輸入頁顯示「輸入字表」／「使用中字表」Picker（`嘸蝦米（已匯入）`）／「匯入 嘸蝦米 字表…」按鈕／狀態「已匯入 370 KB」。
- `ruby tools/check-variant-matrix.rb`（無漂移）、`gen_prefs_table.py --check`、`bash -n yabomish.sh tools/release.sh`、`git diff --check`：通過。
- 註：可選真實 Cangjie 三代／五代 `.cin` 的 env-gated 測試（`YABOMISH_TEST_CANGJIE3_CIN`／`YABOMISH_TEST_CANGJIE5_CIN`）仍需使用者提供字表執行；本機這次以合成 1–5 碼表驗證。原 PR #81 曾於 0.5.x 用 `/tmp` 真表驗證 1065 passed。

## 已知限制／後續（#78）
- 四碼快捷碼／空碼綁定／`PIN:` 仍為嘸蝦米假設，尚未依字表調整。
- WelcomeView 首次精靈仍以嘸蝦米為主；目前由設定 → 輸入切換字表與匯入。
- 行列30（#76）與大易（#77）需要的 `composeKeys`／非數字 selectionKeys／commandLeader 等 keyboard profile 尚未包含。
