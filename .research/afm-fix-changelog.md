# AFM 修復 changelog（review-014-015 Findings 2,3,4,5,6,7,8,9,10）

建置：`./yabomish.sh build` 成功（full 版 IM + Prefs）。未跑測試（Tests 為主代理範圍）。
`afmSuggest` 關閉（預設）時無行為變化：所有新閘門的第一個條件仍是該 pref；
`recordCommitForAFM` 只更新引擎內 64 字語境字串，無 UI／模型呼叫。

## Finding 2（P1）AFM 靜態狀態跨 session 洩漏
- `afmSessionStyle`、`afmPendingWork`、`afmLastSuggestion`、`afmLastContext`、`afmLastTime`
  由 `private static var` 改為 per-instance；宣告移到主 class 本體
  （`YabomishInputController.swift:87-96`，extension 不得含 stored property，第一次建置即為此失敗）。
  僅 `_afmGen` 保持 `static`（跨 session 作廢計數）。
- 新增共用 `invalidateAFMSession()`（`:1598`）：bump `_afmGen` + cancel 本實例 pending +
  清 suggestion/context/time/style。
- `activateServer`（`:399`）呼叫它：新 session 啟用即作廢他 session 在途工作，本實例快取亦清（re-arm 不跨 app 存活）。
- `deactivateServer` 過期（stale）分支（`:484`）與 active 分支（`:503`）都呼叫它——stale 分支不再 early-return 跳過清理。
- `afmComplete26` 顯示前最終 guard（`:1680-1682`）新增 `Self.activeSession === self`（另加於入口／首響應後／變體迴圈頂）；
  `engineDidAFMSuggest`（`:1608`）與 `afmRearmIfNeeded`（`:1700`）亦加 active-session guard。

## Finding 3（P2）rearm 語境檢查
- 引擎新增唯讀 `afmContextText`（`InputEngine.swift:127`，走既有 `sync` 鎖）。
- `afmRearmIfNeeded`（`YabomishInputController.swift:1700-1705`）改要求
  `!afmLastContext.isEmpty && engine.afmContextText == afmLastContext`（精確相等）；舊註解的「近似」說法已改寫。

## Finding 4（P2）Secure Event Input
- 沿用檔案既有 `IsSecureEventInputEnabled()`（`:124`、`:575` 同一 API）。
- `engineDidAFMSuggest`（`:1611-1613`）：secure 時 bump gen + cancel 本實例 pending 後 return（連同進場前排程一併作廢）。
- `afmRearmIfNeeded` 同樣 guard；`afmComplete26` 入口與最終 guard 亦含 secure 檢查（排程後才切入密碼欄的情況）。

## Finding 5（P3）FreqTracker idle 排程 churn
- `FreqTracker.swift`：`dirtySinceIdle` 改為 `lastRecordAt: Date?`（`:41`）。
- `scheduleIdleRebuild()`（`:232-235`）只 stamp 時間並確保 item 存在（不再 cancel+重建）；
  新增自排程 `scheduleIdleRebuildItem(after:)`（`:238-257`）：item 觸發清槽位後，未滿 30s 依剩餘時間重排自己，滿 30s 才走原 bgQueue flush。
- `flushAll()`（`:260`）、`reset()`（`:485`）改清 `lastRecordAt`。語意不變：最後一筆 record 後 30s 落盤、低頻詞不卡 pending、無 flush storm；存取仍限主執行緒路徑（與原 `dirtySinceIdle` 相同前提）。

## Finding 6（P3）commit 路徑 AFM 記帳
- 抽共用 helper：`recordCommitForAFM(_:)`（`InputEngine.swift:975-978`，換行清空／附加／64 字上限）與
  `maybeTriggerAFM()`（`:982-988`，閘門：afmSuggest ∧ 非同音 ∧ 非注音 ∧ 非英文）。
- `_commitText` 改用 helper（`:1034`、`:1070`），行為與原版一致（觸發點、條件不變，僅多排除英文模式，見 Finding 7）。
- `_commitSnippet`（`:1100-1101`）：更新語境＋觸發 AFM（觸發 bump gen，前一筆排程以新語境重排）。
- 同音 step 2 直送（`:416`）、拼音選字（`:533`）：只 `recordCommitForAFM` 更新語境、**不觸發**——註解已說明：反查字非連續組字結果，以其續寫會汙染 AFM 語境（且 `_commitText` 路徑原條件亦排除同音觸發）。
- 附帶：`,,LH`（`:674-676`）、`,,H`（`:777-779`）多行直送改走 `recordCommitForAFM`（含換行依規則清空語境，原版兩者皆漏）。

## Finding 7（P3）英文模式
- 引擎觸發端 `maybeTriggerAFM` 增加 `!_isEnglishMode`（`InputEngine.swift:984`；旗標名實測為 `_isEnglishMode`）。
- Controller 端：`engineDidAFMSuggest` 入口、`afmComplete26` 全部 guard、`afmRearmIfNeeded` 均加 `!engine.isEnglishMode`（`YabomishInputController.swift:1614, 1646-1647, 1661-1662, 1669-1670, 1681-1682, 1701`）。
- 未刻意在 `toggleEnglishMode`／`setEnglishMode` 加 cancel：英文模式直送繞過引擎、也不排程新 AFM，completion 與 rearm 的 guard 已使在途／快取結果必然失效，額外 cancel 無可觀察差異。

## Finding 8（P3）`afm` 保留前綴
- `CommaCommandRunner.swift:242` 與 `AIConfigValidation.swift:20` 兩份清單同步加 `"afm"`（副本比對測試仍應通過；測試擴充屬主代理範圍）。
- 未改 `customOverridesBuiltin`：依 task 指定只加清單。GUI 驗證（`AIConfigValidation:70` 的 hasPrefix 檢查）自此拒絕 `afm*` 鍵；手改 commands.json 的 `afm*` text 條目仍可能經早派送覆蓋內建（與 pr/ai 讓位設計相同，屬已知殘餘）。

## Finding 9（P3）`,,AFM` 未開啟提示
- `InputEngine.swift:628-640`：`,,AFM` 與 `,,AFMR` 在 `!prefs.afmSuggest` 時 toast `AFM 未開啟（設定 → 聯想）` 並 return，不呼叫 `engineDidAFMSetStyle`。
- `,,AFMR` 抉擇：**同樣 toast 而非靜默重置**——未啟用時重置本無效果，靜默會讓使用者誤以為已生效；註解已說明。

## Finding 10（P3）pref 夾取
- `Prefs.swift:139`：snapshot 載入 `afmCandidateCount` 夾 1...3（與 setter 及既有 pauseSeconds 載入夾限一致）。
- `PrefsStore.swift:80`（candidateCount 1...3）、`:84`（pauseSeconds 0.6...2.0）：getter 補夾，與 setter 一致。

## 未修／刻意不做
- Finding 8 的 `customOverridesBuiltin` 讓位行為（見上）——task 指定範圍僅清單本身。
- Finding 7 未在模式切換處主動 cancel（理由見該節）。
- 其餘 Findings（1, 11–14）不在本工單範圍，未觸碰；`DataDownloader.swift` 的工作區修改非本代理所為。
