# 實驗：詞快拼（2／3／4 字詞合併表：HHHH／HHH／HTHT）

此分支（`feat/word-quickinput`）做可關閉的詞快拼，預設關閉；一般嘸蝦米單字輸入與 `,,` 指令不受影響。詞碼表不內建、不提交：由使用者用自己的 `liu.cin`＋開放詞頻在本機產生，再從設定程式匯入。

## 規則

- **2／3／4 字詞合併同一張表**（不含 1 字詞；單字走一般 CIN）：
  - **4 字詞**：4 碼，預設 `HHHH`（每字第 1 碼），可自填 4 個 H/T（`wordQuickPattern`）
  - **3 字詞**：3 碼，預設 `HHH`（每字第 1 碼），可自填 3 個 H/T（`wordQuickPattern3`）
  - **2 字詞**：4 碼，固定 `HTHT`＝第 1 字首碼＋尾碼、第 2 字首碼＋尾碼；H＝該字最短字母碼首碼、T＝尾碼
- 詞庫：萌典＋新聞詞全留；Wiki 詞頻 **≥100（精簡）** 收錄
- 排序：**各字長內**新聞與 Wiki 各自總詞頻正規化等權合併（50:50）；加 2／3 字詞不改變 4 字詞原本排序。**同碼候選全部保留，不為去重刪詞**（`WordQuickTable` 只對同一 code 內完全相同詞去重，上限 256 候選/碼）
- 操作（混合模式）：一般 CIN 單字照常打（1–3 碼前綴、snippet、fuzzy、autoCommit、VRSF 皆保留）；到 3 碼附加 3 字詞候選、到 4 碼合併一般 CIN 字候選與 4 碼詞候選（2 字詞與 4 字詞共用 4 碼候選清單）。Space 選第 1、`v/r/s/f` 選第 2–5（沿用 VRSF）、候選窗選第 6 以後；`,,` 指令維持；關閉後回到一般 CIN

## 2／3／4 字合併表量測（Wiki ≥100，實際產表）

表：`~/Downloads/yabomish-wordquick-all-234.tsv`（14.4MB、559,154 行；未進 repo）

| 分組 | 詞數 | 碼數 | 平均/碼 | 最大同碼 | >5 同碼 | >9 同碼 | top-1 詞頻覆蓋 | top-5 詞頻覆蓋 | 最壞同碼例 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| 2 字詞 HTHT（單獨看） | 230,017 | 139,638 | 1.65 | 47 | 2,383 | 262 | 96.11% | 99.97% | `wowo` 47（河谷、活活…） |
| 3 字詞 HHH（單獨看） | 248,363 | 17,446 | 14.24 | 227 | 13,977 | 10,237 | 65.86% | 91.52% | `www` 227（游泳池、淡水河…） |
| 4 字詞 HHHH（單獨看） | 80,772 | 66,398 | 1.22 | 100 | 97 | 15 | 96.80% | 99.96% | `oooo` 100（嘰嘰喳喳…） |
| 4 碼合併（2 字＋4 字同碼） | 310,789 | 182,362 | 1.70 | 126 | 3,391 | 388 | 95.34% | 99.95% | `oooo` 126；23,674 碼混合 2/4 字詞 |
| **全表（3 碼＋4 碼）** | **559,152** | **199,808** | **2.80** | **227** | **17,368** | **10,625** | **85.75%** | **97.20%** | `www` 227 |

- top-1／top-5 為分數覆蓋率（各字長內新聞＋Wiki 正規化合併）；全表當量混合 2/3/4 字質量。分數 0 的萌典-only 詞保留但不計詞頻質量（57,228 列）。
- 範例：`caoo` → 8 候選（4字 中華民國、2字 東晉、多哈…）；`aaaa` → 13 候選（4字 鏗鏗鏘鏘、鎂鋁合金…）；`www` → 3字 游泳池、淡水河、滯洪池…227 個；`wowo` → 2字 河谷、活活、滴滴…47 個。
- **結論**：2 字 HTHT（top-1 96.11%、max 47）與 4 字 HHHH（top-1 96.80%、max 100）合併後仍有 top-1 95.34%、top-5 99.95%；3 字 HHH 撞碼嚴重：平均 14.24 詞/碼、最大 227、13,977/17,446 碼 >5、top-1 僅 65.86%、top-5 91.52%（但仍在 VRSF 五鍵覆蓋內，其餘靠候選窗）。使用者已要求 2/3/4 併表並接受重複，因此全部保留；3 字詞長尾是後續若要改善可再調排列或加長碼的優先項目。
- 表大小 14.4MB／559,154 行；`WordQuickTable` loader 上限已調整為 64MB／1,000,000 行；最大同碼 227 < 256，全部候選保留。

## 4 字詞 16 種排列（單獨 4 字表，Wiki ≥100，每排列 80,772 詞）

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

- 16 種排列表僅寫在說明文件；設定 UI 提供 4字／3字排列自填欄位，不列全部表格；2字固定 HTHT。
- 4 字資料檔（本機下載、未進 repo）：`~/Downloads/yabomish-wordquick-4code/{PATTERN}.tsv`、`manifest.csv`、`README.md`（16 份，每份約 2.4MB）。

## 設定程式

設定程式 →「輸入」→「4 碼詞快拼（實驗）」：

1. **排列欄位**：4字排列預設 `HHHH`、3字排列預設 `HHH`，各可自填 4／3 個 `H`/`T`（正規化大寫；需搭配 `tools/build_word_quick.py --pattern／--pattern3` 產生對應表）；2字固定 `HTHT`（不另設欄位）
2. **匯入詞碼表⋯**：選擇 `.tsv` 或 `.txt`；驗證 3 或 4 字母 code＋詞、UTF-8、≤64MB、≤1,000,000 行；原子寫入 `sharedDir/word_quick.tsv`（0600）並通知 IM 重載。表頭 `pattern=`／`pattern3=`／`pattern2=` 會自動同步／顯示
3. **啟用詞快拼**：預設關閉；沒有有效詞碼表時即使勾選也不會生效（切回一般 CIN）；匯入後重新啟用
4. 詞碼表路徑依 variant 隔離：`~/Library/Application Support/Yabomish/word_quick.tsv`（dev：`YabomishDev`；nano：`YabomishNano`）

偏好鍵（schema 93 鍵）：`wordQuickEnabled`（bool，預設 `false`）、`wordQuickPattern`（string，預設 `HHHH`，`^[HT]{4}$`）、`wordQuickPattern3`（string，預設 `HHH`，`^[HT]{3}$`）。

## 引擎行為（混合模式）

- `WordQuickTable`：讀 `code<TAB>word<TAB>score` TSV，允許 `codeLengths`（混合表 `[3,4]`；舊式單長度 `[4]`）；保留順序、大小／行數上限（64MB／1,000,000 行）、code 小寫化；`hasPrefix(_:)` 供 autoCommit 前綴保護；`acceptsCodeLength(_:)` 由引擎判斷 3／4 碼
- **一般 CIN 單字不受影響**：1–3 碼照常顯示一般字候選與前綴、snippet、fuzzy；`v/r/s/f` 不再於一般 CIN 前綴可延伸時攔截選字
- **3 碼合併**：一般 CIN 3 碼精確候選優先，再接 3 字詞候選；「第 4 個字母」會正常延伸成 4 碼，3 字詞候選自然消失（符合一般 CIN 行為）
- **4 碼合併**：一般 CIN 精確候選＋snippet 優先，再接同碼詞候選（2字＋4字，同詞去重）；若 4 碼在一般 CIN 無精確候選，詞候選排在 fuzzy 近似字之前
- Space 選合併後第 1（有 CIN 精確字時先一般字；只有詞時選詞）；VRSF 選第 2–5（3 碼 VRSF 若一般 CIN 可延伸前綴則仍延伸，不攔截）；候選窗可選其餘；第 5 個字母提交第 1 候選並開始新碼
- Backspace 4→3 時移除 4 碼詞候選、回到一般 CIN 前綴（3 字詞候選可能出現）；wildcard `*` 不套用詞候選；英文模式不套用；`,,` 指令維持
- `InputEngine.setWordQuickMode(enabled:table:)`：直接注入模式（測試／PoC）；`reloadWordQuick(enabled:tablePath:)`：由偏好＋固定路徑載入，以 `size|mtime` 簽章快取，停用或表缺失／壞表時安全回落一般 CIN
- 觸發點：`InputEngine.loadTable()`、`activateServer`、`prefsChanged` 背景通知、`reloadTables`（匯入詞碼表）
- `WordQuickPattern`：4 碼預設 `HHHH`、3 碼預設 `HHH`；`isValid(_, length:)`／`normalized(_, length:)`；無效值回落預設
- `IMEPreferences.wordQuickEnabled` 讓引擎可測試地讀取設定；`DefaultPreferences` 橋接 `YabomishPrefs`

## 建表

```shell
# 2/3/4 字 Wiki 詞頻（一次掃描；也可 --length 4 舊式單長度）
python3 tools/build_wiki_word_freq.py data/wiki_work/wiki_segmented.txt \
  --lengths 2,3,4 --output /tmp/wiki_2_3_4_freq.tsv

# 合併 2/3/4 字詞表（預設 lengths=2,3,4、pattern=HHHH、pattern3=HHH、pattern2=HTHT）
python3 tools/build_word_quick.py \
  --cin "$HOME/Library/Application Support/Yabomish/liu.cin" \
  --moedict /path/to/dict-revised.json.xz \
  --news data/news_word_freq.tsv \
  --wiki-freq /tmp/wiki_2_3_4_freq.tsv \
  --threshold 100 --lengths 2,3,4 \
  --pattern HHHH --pattern3 HHH --pattern2 HTHT \
  --output /tmp/wordquick-all-234.tsv
```

- 只建 4 字：`--lengths 4 --pattern HHHH`；可改 `--pattern` 其他 4字排列、`--pattern3` 其他 3字排列、`--pattern2` 2字 4碼排列（每字對應 pattern2 的兩個位置）。
- 表頭：`# word-quick pattern=HHHH pattern3=HHH pattern2=HTHT lengths=2,3,4 wiki_threshold=100 source_words=... words=... codes=... max_per_code=... words2=... words3=... words4=... codes3=... codes4=... max3=... max4=... missing=0`
- 重複候選全部保留；設定 UI 的排列欄位只做偏好記錄與表頭一致性提示，實際碼由匯入的詞碼表決定。

## 邊界與未做

- 不內建、不提交嘸蝦米或任何第三方字表；衍生詞碼表（含 Downloads 的 16 份與 all-234）不進 repo
- 目前支援 2／3／4 字詞；1 字詞仍由一般 CIN 單字流程負責
- 3 字詞 HHH 撞碼嚴重（top-5 91.52%、max 227）；全部保留，靠 VRSF 前五＋候選窗；若未來要改善可考慮換 3 字排列、4 碼或只收高頻 3 字詞
- 2 字詞固定 HTHT，尚未提供 UI 自填；4字／3字排列可自填
- 詞碼表未自動隨 `liu.cin` 更新重建；資料或用戶表改變後需重新產生／匯入
- 候選排序依各字長內新聞＋Wiki 合併詞頻；未接個人學習排序
- 全型／英文模式仍走原本流程；詞快拼只在中文模式字母輸入時啟用

## 驗證

- `./yabomish.sh test`：**1104 passed, 0 failed**（預設；含 WordQuick 混合長度 3/4 碼解析、3 碼＋4 碼合併候選、2/4 字共用 4 碼、VRSF、一般 CIN、schema 93 鍵與 CLI/skill 測試）
- 加真實表環境變數（`YABOMISH_TEST_WORDQUICK_TSV=all-234.tsv`、`YABOMISH_TEST_REAL_CIN=liu.cin`）：**1123 passed, 0 failed**（含 production `reloadWordQuick` 載入合併表、真實嘸蝦米 `a`／`ab` 單字、`aaaa` 詞快拼、`www` 3字混合候選、`wowo` 2字 HTHT、`caoo` 4字 HHHH）
- 真實合併表（per-length normalization）：`words=559152 (2=230017,3=248363,4=80772) codes=199808 (3=17446,4=182362) max_per_code=227 (3=227,4=126) missing=0`
- 測試涵蓋：混合表 parser（3/4 碼接受、2/5 碼拒絕、legacy 4-only loader）、3字排列預設／驗證、`hasPrefix`、3碼混合（CIN 字優先、選候選詞、第4碼轉4碼候選）、4碼混合（2字與4字共用）、VRSF、fuzzy 優先權、overlong、backspace、停用回 CIN
- Dev `0.5.21-beta-dev.20270101.2121.883ff70` 已建置與安裝；dev prefs `wordQuickEnabled=true`、`wordQuickPattern=HHHH`、`wordQuickPattern3=HHH`；`word_quick.tsv` 已換成 559,152 詞合併表（0600）。Production reload＋真實 CIN／合併表自動測試 1123 passed；本輪實機文字客戶端輸入源連接不穩，2／3／4 字實機操作待下一輪前台測試（一般字與 4 字已於前版 50ea6eb 實機驗證）
