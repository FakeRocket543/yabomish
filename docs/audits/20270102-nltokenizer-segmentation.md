# 2027-01-02 報告：NLTokenizer 繁中斷詞整合（#85）

## 目標
以 macOS NaturalLanguage framework 提供共用繁中斷詞，先接入快捷碼頁詞庫查詢，作為個人詞庫（#83）與後續輸入校訂（#89）基礎。

## 實作
- `YabomishIM/Sources/Shared/ChineseWordSegmenter.swift`
  - `segments(in:language:)`：`NLTokenizer(unit: .word)`、預設 `.traditionalChinese`；回傳 `Segment { text, range }`（range 可切回原字串）。
  - `words(in:language:)`：只取詞字串；空白／標點不產生 token；空字串安全回空陣列；每次呼叫建立新 tokenizer（避免 NLTokenizer 非執行緒安全共用）。
  - 純系統本機 API；不打包模型、不下載、不上傳。
- `YabomishPrefs/Sources/ShortcutTab.swift`：詞庫查詢輸入 ≥2 字時，即時顯示「斷詞：台北 ／ 車站 ／ 附近 ／ 牛肉麵」預覽（可選取文字，Accessibility 合併 label）。
- 建置接線：`yabomish.sh`、`tools/release.sh`、`YabomishIM/Tests/run_tests.sh` 加入 `-framework NaturalLanguage`；Prefs shared source 清單加入 `ChineseWordSegmenter.swift`。macOS 14 target 編譯通過。

## 驗證
- `./yabomish.sh test`：**1150 passed, 0 failed**（新增 `testChineseWordSegmenter` 15 assertions：繁中長句、標點排除、range 還原、mixed English/number/Chinese、簡中、空字串、純標點）。
- `./yabomish.sh build full`、`./yabomish.sh build nano`：成功。
- Prefs UI e2e：以隔離 suite 開啟「快捷碼」頁，實際鍵入「台北車站附近牛肉麵」，AX 觀察到
  `斷詞預覽：台北、車站、附近、牛肉麵、台北、車站、附近、牛肉麵`（即時更新）。

## 限制／下一步
- 目前只做查詢分詞預覽，不改變既有 WBMM 前綴查詢語意。
- 後續可直接用 `ChineseWordSegmenter` 於個人詞庫語料分詞（#83）、重複／OOV 輸入校訂（#89）與相似詞候選切詞（#86–#88）。
