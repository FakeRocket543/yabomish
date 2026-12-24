# English Word Bigram — 資料來源

next-word 預測語料,**全程 CC BY 洗白鏈**(取代初版 Norvig count_2w,其授權未明已退役)。

> **Leipzig 授權分界**(官方 Terms of Usage):**下載語料檔 = CC BY 4.0**(本專案所用);
> WWW/API 查詢資料 = CC BY-NC(本專案**不用** API 路線,既因技術不可達也因授權)。
> 必要署名:© Universität Leipzig / Sächsische Akademie der Wissenschaften / InfAI,
> 引用 Goldhahn, Eckart & Quasthoff, LREC 2012。

## 雙來源合併

| 來源 | 內容 | 授權 | 角色 |
|---|---|---|---|
| Leipzig Corpora Collection `eng_web_2014_1M` | 右鄰共現(經 predictive-bigrams 衍生 TSV) | CC BY 4.0(下載語料;署名見上) | web 寄存器主體 |
| Tatoeba `eng_sentences.tsv` | 204 萬口語句,自行斷詞取句內 bigram | CC BY 2.0 | 口語/對話寄存器(i→don't 類) |

- 兩者同為百萬句級,raw count 直接加總(重疊對=證據融合)
- Leipzig 衍生檔兩缺陷在消費端修復:大小寫變體重複列合併、
  單字母 i/a 由 Tatoeba 補回
- Tatoeba 吉祥物名 tom/mary 屬資料集人造偏差(量級堪比 you),denylist 剔除
- 縮寫式 don't/it's 連撇號收——口語寄存器主體
- count<2 噪尾截除(75% 對,品質無損體積 3.1MB→1.3MB)

## 授權鏈備忘(誠實版)

Leipzig 原始資料為 CC BY。但本建置實際通路是 predictive-bigrams 的
衍生 TSV——該 repo **無 LICENSE 檔**(GitHub API: license null),
僅 README 聲明衍生資料以 CC BY 隨 Leipzig 署名轉散布。CC BY 本身
允許衍生再散布,故鏈合法成立;但嚴格說這是「二手衍生+自述授權」,
不是從原廠直接再生。**待辦:downloads.wortschatz-leipzig.de 恢復
可達後,以 eng_web_2014_1M 原包重新生成取代**(2026-12-24 實測
139.18.x.x 全網段從台灣 100% 丟包,SAW 學院倉庫同段同死)。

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
python3 tools/build_wbmm.py english_2w merged.tsv english_bigram.bin
# (MIN_COUNT 環境變數控制截尾,預設 2)
```

(eng_sentences.tsv/leipzig TSV 體積大或屬中間產物,皆不入 git)

## 驗證基線

20 詞探針全命中;thank→you、i→don't、don't→think/know、going→to。
31,871 keys / 116,232 vals / 1.3MB。

## 消費

YabomishIM/Sources/Shared/EnglishBigram.swift(空格落詞後 next-word 預測,
開關 englishNextWord 預設開)

## 英文常用詞表（english_10k.txt）

前綴補全（EnglishTrie）用的 10,000 詞表，**同一 Tatoeba 授權鏈**（CC BY 2.0）。

- **來源**：`eng_sentences.tsv`（204 萬句，與 bigram 口語半部同一檔）
- **產出**：`tools/build_english_10k.py` 斷詞計數取前 10,000（過濾同 bigram 建置：
  `[a-z]` 純字母、單字母只留 i/a、denylist tom/mary；縮寫式含撇號不入詞表）
- **格式**：每行一小寫詞，依頻率排序；`YabomishIM/Resources/english_10k.txt`
- **重建**：
  ```bash
  python3 tools/build_english_10k.py yabomish_data/english_bigram/eng_sentences.tsv \
      YabomishIM/Resources/english_10k.txt
  ```
- **沿革**：原為 google-10000-english（Norvig count_1w → Google Web Trillion
  Word Corpus，上游無 LICENSE 檔、標「Public Domain」無據）——2026-12-24
  更換為 Tatoeba 衍生以統一 CC BY 2.0 授權鏈。
