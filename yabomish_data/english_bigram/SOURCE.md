# English Word Bigram — 資料來源

- **檔案**: count_2w.txt(5.5MB, 286,358 行)——**不入 git**(授權未明,不轉散布),
  重建請自行 `curl -sL -o count_2w.txt https://www.norvig.com/ngrams/count_2w.txt`
- **來源**: Peter Norvig, https://www.norvig.com/ngrams/count_2w.txt
  (出自 Google Web Trillion Word Corpus, Brants & Franz 2006)
- **格式**: `word1 word2<TAB>count`,case-sensitive
- **授權注意**: Norvig 頁面僅對 code 給 MIT;**資料本身無明示授權**,
  底層語料原由 LDC 散布。dev/試用階段無礙;**公開 release 前應以
  Leipzig Corpora (CC BY) 重建取代**(評估見 .research/english-bigram-sources.md)
- **清洗**: 雙方皆純小寫字母才留(濾數字/大寫起頭/專名碎片),
  每 key 取 count 前 8 → 16,824 keys / 63,695 vals / 713KB WBMM
- **建置**: `python3 tools/build_wbmm.py english_2w count_2w.txt english_bigram.bin`
- **消費**: YabomishIM/Sources/Shared/EnglishBigram.swift
  (空格落詞後 next-word 預測,開關 englishNextWord 預設開)
