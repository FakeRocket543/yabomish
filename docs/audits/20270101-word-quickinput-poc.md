# 實驗：4 碼詞快拼（Word Quick）

此分支（`feat/word-quickinput`）做可關閉的 4 碼詞快拼，預設關閉；一般嘸蝦米輸入與 `,,` 指令不受影響。詞碼表不內建、不提交：由使用者用自己的 `liu.cin`＋開放詞頻在本機產生，再從設定程式匯入。

## 規則

- 對象：**4 字詞**（不是 4 碼字）
- 排列：每個位置對應第 1–4 字；`H`＝該字最短碼首碼、`T`＝尾碼
  - 預設 **HHHH** ＝第1–4字都取**首碼（H）**，即「每字首碼」，最直覺、最好想像
  - 4 個位置共 16 種 H/T 排列，全部可由使用者自填（設定程式預設 HHHH，欄位可輸入任何 4 個 H/T）
- 詞庫：萌典＋新聞詞全留；Wiki 詞頻 **≥100（精簡）** 收錄
- 排序：新聞與 Wiki 各自總詞頻正規化後等權合併；**同碼候選全部保留，不為去重刪詞**（`WordQuickTable` 只對同一 code 內完全相同詞去重，上限 256 候選/碼）
- 操作（混合模式）：一般 CIN 單字照常打（1–3 碼前綴、snippet、fuzzy、autoCommit、VRSF 皆保留）；4 碼時合併一般 CIN 字候選與 4 碼詞候選。Space 選第 1、`v/r/s/f` 選第 2–5（沿用 VRSF）、候選窗選第 6 以後；`,,` 指令維持；關閉後回到一般 CIN

## 16 種排列與量測（Wiki ≥100，每排列 80,772 詞）

| 排列 | 碼數 | 最大同碼 | top-1 詞頻覆蓋 | top-5 詞頻覆蓋 | 備註 |
|---|---:|---:|---:|---:|---|
| **HHHH（預設）** | 66,398 | 100 | 96.80% | 99.96% | 每字首碼、最好想像；top-1 最高；最大同碼 100（oooo）、97 碼 >5、15 碼 >9 |
| HHHT | 65,606 | 21 | 96.68% | 99.99% | |
| HHTH | 65,854 | 20 | 96.64% | 99.99% | |
| HHTT | 64,166 | 21 | 96.27% | 99.98% | |
| HTHH | 65,174 | 25 | 96.48% | 99.98% | |
| HTHT | 63,731 | 22 | 96.16% | 99.98% | |
| HTTH | 64,289 | 11 | 96.05% | 99.99% | |
| HTTT | 62,310 | 13 | 95.58% | 99.98% | |
| THHH | 65,696 | 17 | 96.73% | 99.99% | top-1 次高 |
| THHT | 64,687 | **9** | 96.53% | **99.99%** | 最大同碼最低（高覆蓋群中）；top-1 比 THTH 高 0.27pp |
| THTH | 64,126 | 15 | 96.26% | 99.99% | 尾頭尾頭；6 碼超過 9 同碼（最多 15）、130 碼超過 5 同碼 |
| THTT | 62,563 | 12 | 95.70% | 99.97% | |
| TTHH | 63,600 | 13 | 95.86% | 99.98% | |
| TTHT | 62,011 | 11 | 95.59% | 99.99% | |
| TTTH | 61,995 | 13 | 95.47% | 99.97% | |
| TTTT | 59,897 | 25 | 94.74% | 99.92% | |

- top-1／top-5 為各排列產生表的分數覆蓋率（新聞＋Wiki 正規化合併）；HHHH 最大同碼 100（最壞 `oooo`）、15 碼超過 9、97 碼超過 5；THHT 最大 9、0 碼超過 9；THTH 最大 15（`ajoj`）、6 碼超過 9。
- 預設先由 THHT 改 THTH，再依使用者回饋改為 **HHHH**（每字首碼最好想像、最好記）。HHHH 的 top-1 最高（96.80%），top-5 99.96%（皆在 VRSF 五鍵覆蓋內）；代價是長尾較長（最大同碼 100，例如 `oooo`、`aaaa` 這類首碼全同的組合），使用者已明確表示重複無所謂；其餘排列可自填並以 `--pattern` 產生。
- 資料檔案（本機下載、未進 repo）：`~/Downloads/yabomish-wordquick-4code/{PATTERN}.tsv`、`manifest.csv`、`README.md`（共 16 份，每份約 2.4MB；各 80,772 詞）。
- 重複／撞碼不會被視為錯誤：全部列入同碼候選，依詞頻排序；使用者可自行改排列而不影響引擎。
- 16 種排列表僅寫在說明文件；設定 UI 只提供「排列」自填欄位，不列全部表格。

## 設定程式

設定程式 →「輸入」→「4 碼詞快拼（實驗）」：

1. **排列**：預設 `HHHH`（每字首碼），可自填 4 個 `H`/`T`（正規化大寫；需搭配 `tools/build_word_quick.py --pattern` 產生對應表）
2. **匯入詞碼表⋯**：選擇 `.tsv` 或 `.txt`；驗證 4 字母 code＋詞、UTF-8、≤64MB、≤500,000 行；原子寫入 `sharedDir/word_quick.tsv`（0600）並通知 IM 重載。若表頭有 `# word-quick pattern=XXXX`，排列會自動同步
3. **啟用 4 碼詞快拼**：預設關閉；沒有有效詞碼表時即使勾選也不會生效（切回一般 CIN）；匯入後重新啟用
4. 詞碼表路徑依 variant 隔離：`~/Library/Application Support/Yabomish/word_quick.tsv`（dev：`YabomishDev`；nano：`YabomishNano`）

偏好鍵：`wordQuickEnabled`（bool，預設 `false`）、`wordQuickPattern`（string，預設 `HHHH`，schema 格式 `^[HT]{4}$`）。

## 引擎行為（混合模式）

- `WordQuickTable`：讀 `code<TAB>word<TAB>score` TSV，保留順序、大小／行數上限、code 4 字母小寫化；`hasPrefix(_:)` 供 autoCommit 前綴保護
- **一般 CIN 單字不受影響**：1–3 碼照常顯示一般字候選與前綴、snippet、fuzzy；`v/r/s/f` 不再於一般 CIN 前綴可延伸時攔截選字（修正一般字打不出來的回歸）
- **4 碼合併**：`_refreshCandidates` 先跑一般 CIN 精確候選＋snippet，再把 `WordQuickTable` 同碼詞候選附加在後（同詞去重、保留排序）。若 4 碼在一般 CIN 無精確候選，詞候選排在 fuzzy 近似字之前（避免 `caoo` 被 fuzzy 單字搶先）
- Space 選合併後第 1（同時有 CIN 精確字時先一般字；只有詞時選詞）；VRSF 選第 2–5；候選窗可選其餘；第 5 個字母提交第 1 候選並開始新碼
- Backspace 由 4 碼退到 3 碼時移除詞候選、回到一般 CIN 前綴；wildcard `*` 不套用詞候選；英文模式不套用；`,,` 指令維持
- `InputEngine.setWordQuickMode(enabled:table:)`：直接注入模式（測試／PoC）；`reloadWordQuick(enabled:tablePath:)`：由偏好＋固定路徑載入，以 `size|mtime` 簽章快取，停用或表缺失／壞表時安全回落一般 CIN
- 觸發點：`InputEngine.loadTable()`、`activateServer`、`prefsChanged` 背景通知、`reloadTables`（匯入詞碼表）
- `WordQuickPattern`：`H/T` 4 碼驗證；無效值回落 `HHHH`
- `IMEPreferences.wordQuickEnabled` 讓引擎可測試地讀取設定；`DefaultPreferences` 橋接 `YabomishPrefs`

## 建表

```shell
python3 tools/build_word_quick.py \
  --cin "$HOME/Library/Application Support/Yabomish/liu.cin" \
  --moedict /path/to/dict-revised.json.xz \
  --news data/news_word_freq.tsv \
  --wiki-freq /tmp/wiki_4char_freq.tsv \
  --threshold 100 --pattern HHHH \
  --output /tmp/wordquick-hhhh-100.tsv
```

其他排列：把 `--pattern` 改成 16 種 H/T 之一（例：`THHT`、`THTH`、`TTHH`、`TTTT`）；重複候選全部保留。設定 UI 的排列欄位只做偏好記錄與表頭一致性提示，實際碼由匯入的詞碼表決定。

## 邊界與未做

- 不內建、不提交嘸蝦米或任何第三方字表；衍生詞碼表（含 Downloads 的 16 份）不進 repo
- 尚未支援 3 字詞 HHH、2 字詞 4 碼；目前只做 4 字詞
- 詞碼表未自動隨 `liu.cin` 更新重建；資料或用戶表改變後需重新產生／匯入
- 只影響 4 字詞查詢；一般 CIN、注音／拼音反查、同音字、快捷碼、`,,` 指令不變
- 候選排序目前依新聞＋Wiki 合併詞頻；未接個人學習排序
- 全型／英文模式仍走原本流程；詞快拼只在中文模式字母輸入時啟用

## 驗證

- `./yabomish.sh test`：**1078 passed, 0 failed**（預設；含混合模式單元：一般 CIN 1/2 碼、VRSF 不攔前綴、4 碼碰撞 CIN 字優先、word-only 碼優先於 fuzzy、backspace、5 碼提交、停用回 CIN）
- 加真實表環境變數（`YABOMISH_TEST_WORDQUICK_TSV=HHHH.tsv`、`YABOMISH_TEST_REAL_CIN=liu.cin`）：**1088 passed, 0 failed**（含真實嘸蝦米 `a`／`ab` 單字＋`aaaa` HHHH 詞快拼混合 smoke test）
- 真實資料建表（修訂表頭前後資料列逐位元相同）：THHT `words=80772 codes=64687 max_per_code=9`；HHHH `words=80772 codes=66398 max_per_code=100`；皆 `missing=0`
- `./yabomish.sh build full`（含 Prefs app）與 `./yabomish.sh build nano`：成功
- `python3 tools/gen_prefs_table.py --check`：92 鍵同步；`ruby tools/check-variant-matrix.rb`、`bash -n yabomish.sh`、`git diff --check`、`py_compile`：通過
- 實際啟動 built `YabomishPrefs.app`（隔離 suite）目視確認「輸入」頁「4 碼詞快拼（實驗）」區塊、排列欄位與未匯入提示正常顯示
- Dev 0.5.21-beta-dev（commit `50ea6eb`，HHHH 表）：實際以測試文字客戶端切 dev 中文模式操作——一般字 `a`＋Space→「對」、`ab`＋Space→「鎮」；4 碼詞 `caoo` 顯示候選「中華民國」，Space→「中華民國」。確認一般 CIN 單字與 HHHH 4 碼詞同時可用
