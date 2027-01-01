# 2027-01-02 報告：本機 deterministic 輸入校訂（#89）

## 目標
提示最近送出的字詞可能過度重複或詞庫查無此詞；不依賴 AFM，不自動改字、不阻擋輸入。

## 實作
- `YabomishIM/Sources/Shared/InputProofreader.swift`
  - 取最近 24 字元窗口；同字連續 ≥3（「打打打」）、常見虛詞雙字（「的的」）、相鄰相同詞（「台北 台北」「hello hello」）。
  - 詞庫查無此詞：以 `ChineseWordSegmenter`（#85）切詞，只查最新一個 ≥2 字純中文詞；詞庫回 nil 時不提示，避免誤報。
  - 文案固定「可能重複：…」「詞庫查無此詞：…（仍可送出）」。
- `WikiCorpus.containsWord(_:)`（#89）：以已載入的 WBMM `word_ngram`／`word_news` 做 key+suffix 精確比對；資料未載入回 nil；MINIMAL stub 回 nil（不誤報）。
- `InputEngine`：
  - 新增 `proofreadEnabled` 偏好（預設 **false**，schema 98→**99 鍵**；Input 頁「輸入校訂提示」開關）。
  - `_commitText` 更新最近送出文字後呼叫 `maybeShowProofHint()`；限 `proofreadEnabled && !IsSecureEventInputEnabled()`。
  - 新委派 `engineDidShowProofHint`，預設沿用 code hint HUD 路徑；每個 commit 最多一則，不自動改字。
- `Prefs` snapshot／`Prefs+Proofread`／`PrefsStore+Proofread`／`IMEPreferences`（測試 mock 預設 false）同步；schema／settings docs 重新產生。

## 驗證
- `./yabomish.sh test`：**1163 passed, 0 failed**（新增 `testInputProofreader` 15 assertions，含重複字／虛詞／詞／英文、未知詞、nil 詞庫、punctuation、empty、window、自訂 tokenizer；schema 99 鍵通過）。
- `./yabomish.sh build full`、`./yabomish.sh build nano`：成功。
- 校訂預設關；analyzer 不觸發任何網路或 AFM。

## 限制／下一步
- 詞庫檢查目前依賴已載入的 WBMM 詞頻（word_ngram／news）；若下載語料不存在則只做重複偵測。
- 誤報控制：專有名詞／人名／新詞可能顯示「查無此詞」；提示為柔和文字、可忽略；不自動修正。
- 接續：#90 AFM 上下文校訂、#91 提示 UI／設定／評估（本輪已先加最小開關與 HUD 提示路徑）。
