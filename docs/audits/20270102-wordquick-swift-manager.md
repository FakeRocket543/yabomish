# 2027-01-02 報告：蝦米詞快拼本機 Swift 生成器、語料選項、adv 與浮動指示器修正（0.6.1-beta）

## 本輪需求
1. 蝦米詞快拼不上傳；不內建／不打包衍生詞碼表，啟動後依使用者選擇的排列與語料在裝置端生成。
2. 管理程式（YabomishPrefs）需有 Swift 版生成器；本機生成不需要手動匯入，按「生成詞碼表」即可；可指定本機自動下載路徑或 repo 資料夾，自動偵測語料。
3. 啟動蝦米詞快拼前讓使用者選語料：萌典／維基／新聞；Wiki 詞頻門檻 50／100／200 三級。
4. 詞快拼提供 adv 版，於「專業詞庫」頁可開啟（納入已啟用專業詞庫詞彙並優先）。
5. 倉頡詞快拼不需裝置端生成，可直接處理／匯入生成結果（待多字表平台，不影響本輪蝦米流程）。
6. 版號推進至 0.6.1-beta。
7. Bug：右下浮動狀態窗選更大字體時整體（背景／留白／視窗）沒有放大。

## 實作
- `YabomishIM/Sources/Shared/WordQuickGenerator.swift`（純 Foundation，無網路／無 Process／無上傳）：
  - 讀使用者 `liu.cin`（UTF-8/Big5、只收 a–z 最短碼）、萌典 JSON（JSONDecoder 只解 title）、新聞／Wiki 詞頻 TSV（嚴格欄數、非負整數、溢位夾限、先驗長度再配置）、可選專業詞庫 WBMM（adv）。
  - 2／3／4 字詞同表：2字 HTHT、3字 HHH、4字 HHHH；各字長內新聞／Wiki 50:50 正規化；同碼依分數／raw 頻率／詞碼點排序；同碼候選全留。
  - 防止 OOM／limits：來源須一般檔案、大小上限 256MB（讀後再檢）、同碼 ≤256、詞條＋2 行表頭 ≤1,000,000、檔案 ≤64MB；輸出目錄 0700、暫存與成品 0600，原子替換並驗證寫入成功；錯誤分散為 missing/tooLarge/unreadable/unsupported/invalidPattern/invalidCIN/invalidJSON/noWords/exceedsLimits/invalidBinary/writeFailed。
  - 表頭附 `sources=moedict,news,wiki`、`wiki_threshold`、`adv=1 adv_terms=N`（adv 開啟時）。
  - **與 Python 參考表位元組完全相同**（559,152 詞、199,808 碼、max 227）。
- `YabomishPrefs/Sources/WordQuickBuildSheet.swift`：改為單一「來源資料夾（本機自動下載路徑或 repo）」＋資料夾選擇；自動偵測 dict-revised.json／news_word_freq.tsv／wiki_freq.tsv；以 store 的語料勾選、Wiki 門檻、排列、adv 產生；生成中鎖定整張 sheet（不可關閉／重複生成）；生成後顯示統計、通知 IM 重載與刷新 UI；不需手動匯入。
- 偏好鍵（schema 98 鍵）：`wordQuickUseMoedict/UseWiki/UseNews`（預設 true）、`wordQuickWikiThreshold`（100；allowed 50/100/200）、`wordQuickAdvEnabled`（false）；IM snapshot、PrefsStore、Prefs+WordQuick 同步。
- `InputTab`：語料勾選（至少一種才可啟用）、Wiki 50 廣／100 精簡／200 嚴 segmented、生成按鈕、表頭語料／門檻／adv 不一致時提示重新生成、候選窗「游標跟隨＋直排」提示與一鍵切換。
- `DomainsTab.swift`（專業詞庫頁）：新增「詞快拼 adv（專業詞庫）」開關；生成時讀入已啟用專業詞庫 WBMM 詞彙（2–4 字、字表可轉碼）並加 0.5 boost。
- 術語：詞快拼（3／4 碼詞輸入）、蝦米詞快拼、倉頡詞快拼；文件／UI／schema 同步；Cangjie 可直接匯入結果。
- 浮動指示器：`ModeIndicatorPolicy.floatingSize` 由固定 68×32 改為以預設 13pt 等比縮放（≤13 保留最小 68×32；>13 背景、留白、全形 badge 空間、高度同步放大）；實際 24pt → 126×60、全形 171×60、18pt → 95×45；policy 測試新增 minimum／medium／large／full-width scaling。
- 版號：CHANGELOG 首個正式版 `0.6.1-beta`（2027-01-02）。
- 其他：`.gitignore` 加入 `word_quick*.tsv`／`wordquick_sources/`；`tools/release.sh` 補 WordQuickTable/WordQuickGenerator 源碼清單（review 發現）。

## Subagents／review／改善
- Scout `WordQuickSwiftScout`：確認純 Foundation 生成器是正確形狀、Prefs/IM sharedDir 差異（Prefs 用 store.dataDirName）、無可用 bundled raw 詞頻、提出 Big5／JSON 記憶體／limits／parity 風險。
- Security reviewer：確認**無任何網路／上傳路徑、無打包衍生表**；找出檔案大小檢查可繞過、長欄位 OOM、整數溢位、0600 try?、symlink/非一般檔、import TOCTOU 等；已修：non-regular 拒絕＋讀後 cap、先驗長度、頻率範圍與 clamped sums、目錄 0700／檔案 0600 嚴格 setAttributes、輸出非一般檔拒絕、寫入錯誤分離、`.gitignore` 防呆。尚未修：import 源檔驗證後再 copy 的 TOCTOU（低風險，來源由使用者本機選取）。
- Reviewer `SwiftGeneratorReview`：找出 release.sh 缺源碼、row limit 未計 2 行表頭、Wiki TSV 欄數與 Python 不一致、寫入錯誤訊息誤導、生成中 UI 可操作、Sendable 捕獲；已修前五項（row cap `outRows+2`、wiki exactColumns、writeFailed、sheet `.disabled(isBuilding)`／`interactiveDismissDisabled`／guard、release.sh）；Sendable 捕獲在 Swift 5 下可運作，維持既有 Prefs GCD pattern，列為未來 strict-concurrency 清理。
- Scout `ModeIndicatorScout`：定位 floatingSize 固定地板為 68×32；證實 prefs→IM→panel 更新鏈正常；縮放修正在同一輪完成。
- Issues：#79 更新狀態與術語；#78/#75 加倉頡詞快拼備註；#74 關閉（已實作＋實機驗證）；新建 #83 個人優先詞庫、#84 統一候選排序（pin／詞快拼／快捷碼 tier 建議）。

## 驗證
- `./yabomish.sh test`：**1135 passed, 0 failed**（預設）。
- 真實資料 parity＋adv：**1166 passed, 0 failed**；Swift/Python 合併表 **byte-identical**；adv WBMM 抽出 >500 詞且 adv-only 生成成功。
- `./yabomish.sh build full` 與 `./yabomish.sh build nano`：成功（含新 sheet／語料選項／adv／指示器）。
- Prefs UI e2e（隔離 Dev suite）：AX 按「生成詞碼表…」→「生成詞碼表」；自動偵測 `YabomishDev/wordquick_sources/{dict-revised.json,news_word_freq.tsv,wiki_freq.tsv}`；生成成功顯示 559,152 詞／199,808 碼；mtime 更新、0600、與 Python 參考表位元組相同。
- 浮動指示器：policy 測試涵蓋 10/13/18/24pt 與全形；dev 實機目視待本輪 dev 重裝後補（若時間不足見 PR 註記）。
- Schema／static：98 鍵同步、`gen_prefs_table --check`、`bash -n`、`git diff --check` 通過。

## 剩餘風險／下一步
- 3 字 HHH 撞碼重（top-5 91.52%、max 227）；依需求全留。
- 個人優先詞庫（#83）、統一候選排序（#84）、倉頡詞快拼（#75/#78）、import TOCTOU、strict concurrency Sendable 清理。
- 詞快拼實機 2/3/4 字操作先前受輸入源連接 harness 不穩影響；engine＋真實 CIN／表已自動驗證。
