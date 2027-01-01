# 實驗：4 碼詞快拼（Word Quick PoC）

此分支（`feat/word-quickinput`）只做可關閉的 PoC，不影響一般嘸蝦米輸入與 `,,` 指令；尚未接到設定 UI。

## 規則（初版）

- 對象：4 字詞
- 排列：**THHT**＝首字第 1 碼 + 第 2 字尾碼 + 第 3 字尾碼 + 第 4 字尾碼；每字取最短且只含 `a–z` 的嘸蝦米碼
- 詞庫：萌典＋新聞詞全留；Wiki 依 **詞頻 ≥100（預設精簡）** 收錄
- 排序：新聞與 Wiki 各自總詞頻正規化後等權合併

## 已落地

- `YabomishIM/Sources/Shared/WordQuickTable.swift`：讀取 `code<TAB>word` TSV，保留優先序、檔大小／行數上限
- `InputEngine.setWordQuickMode(enabled:table:)`：可關閉的固定長度詞碼模式；空白選第 1、`v/r/s/f` 選第 2–5（沿用 VRSF）、候選窗可選第 6 以後；一般 CIN 流程不變
- `tools/build_word_quick.py`：由使用者自己的 `liu.cin`（不提交）與開放語料在裝置端產表
- `tools/build_wiki_word_freq.py`：從斷詞後文字重建 Wiki 4 字詞頻
- `test_word_quick.swift`：解析／引擎流程／模式關閉回歸；可選以環境變數載入真實生成表

## 建表

```shell
python3 tools/build_word_quick.py \
  --cin "$HOME/Library/Application Support/Yabomish/liu.cin" \
  --moedict /path/to/dict-revised.json.xz \
  --news data/news_word_freq.tsv \
  --wiki-freq /tmp/wiki_4char_freq.tsv \
  --threshold 100 --pattern THHT \
  --output /tmp/wordquick-thht-100.tsv
```

## 邊界

- 不內建、不提交嘸蝦米或任何第三方字表；衍生詞碼表不進 repo
- 尚未接 Prefs／命令列開關；需由後續 PR 接設定（精簡 ≥100／廣 ≥50／完整）
- 3 字詞 HHH、2 字詞 4 碼等後續擴充尚未納入此 PoC
- 已量測：THHT + wiki≥100 = 80,772 詞、64,687 碼、THHT 最大同碼 9；新聞＋Wiki 詞頻排序 top-5 覆蓋 99.99%
