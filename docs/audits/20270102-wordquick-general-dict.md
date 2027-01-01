# 2027-01-02 報告：一般詞庫納入蝦米詞快拼（#97）

## 目標
除了萌典／維基／新聞與專業詞庫 adv 外，一般詞庫頁的 12 個一般詞典也可作為詞快拼來源。

## 實作
- 偏好 `wordQuickGeneralDictEnabled`（bool，預設 **false**；schema 99→**100 鍵**）；`Prefs` snapshot／`Prefs+WordQuick`／`PrefsStore+WordQuick` 同步。
- `WordQuickBuildConfig` 新增 `generalPaths`、`generalBoost`（預設 0.5）；`WordQuickBuildResult` 新增 `generalTerms`。
  - 讀一般詞庫頁已啟用的領域 WBMM `.bin`（2–4 字、全漢字、字表可轉碼），與萌典／新聞／Wiki 語料合併。
  - 一般詞庫與 adv 同詞不重複加權：先聯集再套一次 max boost（+0.5）。
  - 生成來源可只含一般詞庫／專業詞庫（無語料時仍可生成）。
  - 表頭有啟用時加 ` general=1 general_terms=N`（與既有 `adv=1 adv_terms=N` 並存）。
- `DomainsTab.swift` 一般詞庫頁新增「詞快拼一般詞庫（一般詞典）」區塊與開關「啟用詞快拼一般詞庫」。
- `WordQuickBuildSheet.swift`：計入一般詞庫狀態（啟用／缺檔警告／納入 N 個詞庫）、結果列顯示一般詞庫詞數；一般詞庫／專業詞庫可作為來源（不再強制一定要有語料）；輸入頁啟用條件同步接受一般／專業詞庫開關。
- 不上傳、不內建、不打包衍生詞表；輸出仍 `word_quick.tsv` 0600。

## 驗證
- 新增 `testWordQuickGeneralDictionarySource`：迷你 WBMM fixture 產生 4 字＋3 字一般詞庫詞、+0.5 boost、header `general=1 general_terms=2`、general-only 生成、general+adv 同詞僅一次 boost。
- `./yabomish.sh test`：**1177 passed, 0 failed**（含 schema 100 鍵與 CLI/skill 測試）。
- `./yabomish.sh build full`、`./yabomish.sh build nano`：成功。
- Prefs UI e2e（隔離 suite，啟用 `domain_chengyu`＋`wordQuickGeneralDictEnabled`）：Build sheet 顯示「一般詞庫（一般詞典）：已開啟」「將納入一般詞庫頁已啟用的 1 個詞典詞彙並優先排序」；按生成成功顯示「已在本機生成並寫入」；輸出 0600、表頭 `general=1 general_terms=16585`。測試後已還原 dev 詞碼表。

## 限制／後續
- 詞快拼表頭 staleness 提示（InputTab）目前只檢查語料／adv 需求，尚未細分一般詞庫變更；重新生成即可。
- 一般詞庫詞仍受 2／3／4 字長度與字表轉碼限制；同碼候選全留，依 #95 補碼研究可再改善碰撞。
