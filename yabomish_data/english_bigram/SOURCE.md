# English Word Bigram — 資料來源

next-word 預測語料,**全程 CC BY 洗白鏈**(取代初版 Norvig count_2w,其授權未明已退役)。

## 雙來源合併

| 來源 | 內容 | 授權 | 角色 |
|---|---|---|---|
| Leipzig Corpora Collection `eng_web_2014_1M` | 右鄰共現(經 predictive-bigrams 衍生 TSV) | CC BY | web 寄存器主體 |
| Tatoeba `eng_sentences.tsv` | 204 萬口語句,自行斷詞取句內 bigram | CC BY 2.0 | 口語/對話寄存器(i→don't 類) |

- 兩者同為百萬句級,raw count 直接加總(重疊對=證據融合)
- Leipzig 衍生檔兩缺陷在消費端修復:大小寫變體重複列合併、
  單字母 i/a 由 Tatoeba 補回
- Tatoeba 吉祥物名 tom/mary 屬資料集人造偏差(量級堪比 you),denylist 剔除
- 縮寫式 don't/it's 連撇號收——口語寄存器主體
- count<2 噪尾截除(75% 對,品質無損體積 3.1MB→1.3MB)

## 重建

```bash
# Leipzig 衍生 TSV(上游 eng_web_2014_1M 不可達時的實際通路)
git clone --depth 1 https://github.com/synth-inc/predictive-bigrams
cp predictive-bigrams/data/en_bigrams_50k.txt leipzig_en_bigrams_50k.txt

# Tatoeba
curl -sLO https://downloads.tatoeba.org/exports/per_language/eng/eng_sentences.tsv.bz2
bunzip2 eng_sentences.tsv.bz2

# 合併 -> bin
python3 tools/build_english_bigram.py leipzig_en_bigrams_50k.txt eng_sentences.tsv merged.tsv
awk -F'\t' '$2 >= 2' merged.tsv > merged_c2.tsv
python3 tools/build_wbmm.py english_2w merged_c2.tsv english_bigram.bin
```

(eng_sentences.tsv/leipzig TSV 體積大或屬中間產物,皆不入 git)

## 驗證基線

20 詞探針全命中;thank→you、i→don't、don't→think/know、going→to。
31,871 keys / 116,232 vals / 1.3MB。

## 消費

YabomishIM/Sources/Shared/EnglishBigram.swift(空格落詞後 next-word 預測,
開關 englishNextWord 預設開)
