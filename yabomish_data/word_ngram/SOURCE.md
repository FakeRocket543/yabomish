# 維基百科詞級 Bigram

- **產出**: `word_ngram.bin`
- **來源**: 中文維基百科 dump → ckip-transformers 斷詞 → 詞級 bigram 統計
- **格式**: JSON `{前詞: [後詞1, 後詞2, ...]}`，按頻率排序
- **筆數**: 78,396 keys(剪 >4 字死重)（已過濾英文/數字/wiki markup）
- **授權**: CC-BY-SA 3.0（維基百科衍生）
- **Build**: `python3 tools/build_wbmm.py bigram_json yabomish_data/word_ngram/word_bigram.json YabomishIM/Resources/word_ngram.bin`
- **清洗**: `_is_clean_key()`+`_is_clean_val()`(值洗 markup 殘渣) 排除 tab、英文、數字開頭、wiki markup

- **上架**: Resources/*.bin 為 gitignore 建置產物,由 `tools/build_corpus_zips.sh <版號>` 打入語料 zip(缺檔 fail-fast),隨 release 上傳;不走 git。
- **狀態**: 2026-12-23 首次實際建置上架管線——此前 SOP 清單雖列名,Resources 無檔,zip 靜默跳件多年。

異體別名: builder 對 臺→台/佈→布/綫→線 生單向別名(+356 key),台灣慣用字形可查。
