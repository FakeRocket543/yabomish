# 2027-01-02 報告：多字表後續（#115／#116／#117／#118）

## #115 真實授權字表 env-gated 測試
- 新增 `YabomishIM/Tests/test_real_tables.swift`：
  - `testOptionalRealArray30Table`（`YABOMISH_TEST_ARRAY30_CIN`）：以 `CINTableStorage.importCIN(profile:.array30)` 匯入到臨時目錄，驗證 maxCodeLength=5、30 字根鍵＋數字 `%keyname`、`%selkey`／`%endkey 1234567890`、`%space_style 2`、`%phase_auto_skip_endkey`、`%quick` 清單（含 `,`）、engine command leader `[[`、compose `, . ; /`。
  - `testOptionalRealDayiTable`（`YABOMISH_TEST_DAYI_CIN`）：驗證 maxCodeLength 1–4、`%keyname` 0–9＋標點、`%selkey '[]-\6789`、命令 leader `~~`、數字字根 lookup、匯入 leader 衝突掃描通過。
  - 無 env 時安全 skip；不打包／不寫入／不提交字表。
- 本機以 `/tmp/ar30-regular.cin`（gontera/array30 v2026-1.11）與 `/tmp/dayi-win.cin`（righthandabacus/dayi_table `7_gcin-dayi-win.cin`）實跑：env 測試全部通過（1489→**1508 passed**），字表未進 repo。

## #116 CIN 進階標頭語意
- `%quick`／`%quickkey`：`parseCINHeaderMetadata` 解析 `%quick begin/end`（與 `%quickkey` 同義）為 `CINTable._quickLists`（上限 5000 codes／每列 256 字元）；新增 `quickCandidates(for:)`／`hasQuickLists`。依 gcin 規格，`%quick` 清單**不混入**可被 Space／翻頁選擇的 `_currentCandidates`，保留作一級／二級簡碼預覽 API（測試：quick-only code 有清單但 lookup/候選為空）。
- 非數字 `%endkey`：`InputEngine.shouldSelectCandidateKey` 接受 `%selkey` 或 `%endkey` 字元（若同時是目前碼有效 compose 延伸仍優先組字）；預設 `endKeys` 改為空（避免未宣告的表把數字誤當 endkey）。
- `%space_style`：維持 style 2 滿碼唯一候選自動送出／重碼 Space 首選；style 4 不主動送字（新測試 style 4 unique 4 碼保持 composing，Space 才送）；style 1／8 沿用 Space 送首選語意，文件說明。
- `%phase_auto_skip_endkey`／`%flag_disp_full_match`／`%flag_disp_partial_match`：保留解析屬性，**明確標為 reserved**（尚未接顯示差異；列入未來 UI 工作）。
- `.bin`-only metadata：明確文件化邊界——有 `.cin` 時即使載入 `.bin` 仍讀 `.cin` 標頭；若僅有 `.bin`（無 `.cin`）則 keyname/endkey/space_style/flags/quick 不會還原（未來可存 CINM 標頭或 sidecar）。
- 邊界測試：200KB 長標頭行仍可正常載入 chardef；標頭讀取維持 1MB/5000 quick 上限。

## #117 多字表剩餘嘸蝦米假設
- `AIConfigValidation`：
  - 新增 `shortcutCodeLength(for cinCodes:)` 依字表實際最長碼決定快捷碼長度（最短 4 碼；Cangjie／行列30 可到 5 碼），`shortcutCodeStatus` 使用動態長度；`shortcutCodeLength` 舊常數保留相容。
  - ShortcutTab 狀態訊息／匯入衝突提示改用動態長度；`ShortcutFileStore.classifyImport` 同步受惠。
- PIN 模式：確認 engine 以任意長度 `_pinCode`／`cinTable.lookup` 運作；新增 5 碼 Array30 PIN 測試（`PIN:abcde`、候選含 盟）。
- `WelcomeView` 第一頁改為「選擇字表」：Picker 列出 6 個 profile＋已匯入狀態，選擇即寫入 active_cin_table 並送 reloadTables；狀態文字依 active profile `.cin` 顯示，不再硬寫嘸蝦米。
- `CommaCommandHelp.helpText(suggestCommands:commandLeader:)`：指令說明動態使用 active profile 命令 leader（`~~`／`[[`／`,,`），由 `CommaCommandHost.commaCommandLeader` 傳入；InputTab 文案補大易／行列30。
- 仍待（#117 部分）：四碼快捷碼檔案的完整 profile-aware 遷移規則（目前動態長度驗證已放寬到 5 碼；舊有 4 碼檔案照用）、Welcome 實機匯入引導 e2e（Picker 已驗）、其他四碼特化內文（如 `AIConfigValidation` preset 註解）已更新。

## #118 命令 leader 衝突處理與可選 leader
- `CINTableProfile`：
  - `availableCommandLeaders(for:)` 提供 `[[`, `]]`, `~~`, `||`, `##`；`supportsCommandLeaderOverride` 僅允許行列30／大易（嘸蝦米／倉頡固定 `,,`，嘗試覆寫會回傳不支援錯誤）。
  - `command_leaders.json`（0600，`hardenDirectory` 清單）保存 per-profile override；`setCommandLeaderOverride` 驗證兩字相同非英數符號，並對已安裝 `.cin` 執行 `commandLeaderConflictCodes` 掃描，衝突時拒絕且不寫檔。
  - `CINTableStorageError.commandLeaderConflict` 改帶完整衝突字碼陣列，訊息顯示數量＋前 5 例；`commandLeaderConflictCodes` 最多收集 64 個 unique 字碼。
- `CINTable` 載入 profile 時讀取 override（`_commandLeaderOverride`）；`InputEngine._commandLeaderLocked` 優先使用 override，因此 `[[`／`~~`／`||` 等於 engine／router／help 全面生效。
- Prefs `InputTab`：行列30／大易顯示「命令前綴」Menu（選項＋恢復預設），變更後寫 override、refresh、送 reloadTables；錯誤（衝突／不支援）以 import alert 顯示。
- 測試：Dayi valid override `||`（0600、engine leader、single/double pipe pending/command）、legacy profile 拒絕 override、衝突掃描回傳全部 `#a/#b/#c` 且 override 不持久化、清除 override fallback `~~`。

## 驗證
- 預設 `./yabomish.sh test`：**1489 passed, 0 failed**。
- 真實字表 env-gated（`/tmp/ar30-regular.cin`、`/tmp/dayi-win.cin`）：**1508 passed, 0 failed**（19 個真表 assertions）。
- `./yabomish.sh build full`／`build nano`：成功；variant matrix／schema／static checks 通過。
- Prefs UI e2e：
  - WelcomeView 第一頁「選擇字表」Picker 實際列出 嘸蝦米／倉頡三代／五代／速成／行列30／大易（含已匯入狀態）。
  - Dayi active 時 InputTab 顯示「命令前綴」Menu（`~~`）與衝突提示。
- 其他：variant matrix／schema／static checks 通過。

## 未完成／後續
- `%quick` 尚未在候選窗提供獨立視覺預覽（目前僅解析/API/測試）；flags/phase 尚未接行為；`.bin`-only metadata 仍未保存。
- 快捷碼仍以 `user_shortcuts.txt` 既有格式為主，未強制遷移舊碼；Welcome 精靈僅選擇 active table，匯入仍由切換到輸入法自動引導。
- 真表 env-gated 測試需使用者自備字表（本機已用 /tmp 樣本驗證，不進 repo）。
