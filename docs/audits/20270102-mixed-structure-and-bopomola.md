# 2027-01-02 補充記錄：Yabomish 混合結構；與善解（BopoMola）模型做法

## 1. Yabomish 是混合結構（不是單一輸入模式）

Yabomish 同時混合三層，討論 reranker 時不能把它當成單一注音式整句解碼：

1. **跨 commit 混合**：同一句話可由正常 CIN 全碼字、3/4/5 碼通用詞快拼（word quick）、個人快拼（`word_quick_personal.tsv`）、快捷碼／snippet、pin、fuzzy 或英文組成。目前送出的歷史只留文字，尚未保存每段來源（provenance）。
2. **同一 composition 候選池混合**：同一碼可同時有完整 CIN 單字與 word-quick 候選（3–5 碼重疊）；#84 pipeline 以 Tier 4 CIN exact 先於 Tier 5 generic word quick，但 pin 可把 word 提升越過 CIN，個人 boost 在 word quick 內重排。
3. **碼長／詞長混合**：1 字、2–4 字詞、通用長詞 4/5 碼、個人詞、長 snippet；碼不是固定長度。

### 別家的混合程度對照
- **0c-ime**：同一句可混全拼、聲母縮寫、任意部分音節縮寫，可有／無聲調；模型直接吃混合長度的音節碼序列。仍是注音／拼音，不是多字表 CIN＋詞快拼。
- **metasequoia／MSIME**：模型不吃碼；引擎先給候選池＋`answers_key`（是否完整覆蓋鍵）＋`trusted_dictionary_hit` gate。候選長短、詞典命中與拼裝候選可混在同一池，但未處理跨 commit 的 shortcode／快捷碼 provenance。
- **RIME**：多 translator／詞典可混單字、詞、片語、使用者詞典（碼長不同）；plugin 重排當前分段。
- **libchewing／新酷音**：音節詞典混合 1 字與多字詞；先補 bigram／LM 與可編輯詞頻。
- **日文 neural kana-kanji**：Viterbi lattice 的字／詞／複合詞不同邊界與詞長，與「詞長混合」相近。
- **主流中文拼音 IME**：簡拼／全拼混打、個人詞庫、長片語常見；不是多字表 CIN。

### 對 #128 reranker 的意義
- 只在 current composition 的 **Tier 5 generic word-quick 子集**重排；完整 CIN、快捷碼、snippet、pin、個人快拼全在 gate 外。
- `CandidateItem` 的 `source/tier/answersWholeKey/trustedDictionaryHit` provenance 要一路帶到 commit；上下文可加入來源類別／信心特徵，否則模型會把通用快拼猜出的詞與全碼確定字等價對待。
- 評測要分層並覆蓋「純全碼句」「全碼＋通用快拼混合句」「含個人快拼／快捷碼」；rescued／harmed 分開報，並斷言確定性 layer 0 模型覆蓋。
- 模型選型：先試**不吃碼**的 context char LM（水杉／Jueju 類）跨多字表；若碼形歧義／縮寫映射貢獻大，再考慮吃快拼碼＋前文＋候選的碼條件模型（需綁碼表／重訓）。

## 2. 善解（BopoMola）如何解釋模型做法

**有，而且公開多層文件**；引用時要注意版本差異：
- **官方「怎麼選字」頁**（<https://bopomola.dev/how>）：流程、五個模型、實測、記憶體組成、避免背題目、試過沒出貨的做法（最新 v1.4.1）。
- **論文 v1**（CC BY 4.0，2026-11-12，<https://bopomola.dev/paper/zh>；英文 PDF 47 頁）：針對 **v0.7.0** 寫出每條決策公式、評測方法、13 次預先登記單次確認（8 成立／5 不成立）、負面結果、限制。**不是最新 v1.4.1 的模型**。
- **現行模型發佈頁 `sj-sr-11-31m`**（<https://github.com/Nanako0129/BopoMola/releases/tag/sj-sr-11-31m>）：`會意` SJ-SR-11-31M（SJTL0007）的檔案格式、參數、訓練方式、融合參數、SHA、授權與語料來源。
- **技術對照報告**（<https://bopomola.dev/project-key>）：與 Project Key 的架構／格式／訓練／成品獨立性比較，含 8L/512d 等細節。
- **開源與授權頁**（<https://bopomola.dev/licenses>）：模型訓練文字與授權。

### 2.1 現行流程（v1.4.1）
1. **同步解碼器（每鍵）**：Rust 核心；詞庫 lattice＋分層 n-gram：
   - 通語 `SJ-LM-8-18M`：詞 bigram（18,000,000 組）
   - 辨類 `SJ-WC-7-512C`：512 類詞類表
   - 承接 `SJ-KN-3-650K`：Kneser–Ney 平滑
   - 連文 `SJ-CX-4-11M`：詞三元表（11,000,000 組）
   - 另加讀音機率項、前文重現（游標前 64 字）、改選記憶、自訂詞、詞包。
   - 產生前 64 名路徑；第一名立即顯示，每鍵同步路徑（Apple M6 引擎 p95 0.62 ms 到組字更新）。
2. **非同步神經重排（停頓／背景）**：`會意` SJ-SR-11-31M 只在解碼器前 8 名之間重排、**從不產生新字**：
   - 論文 v0.7 版：6 層、d=384、6 頭、14.6M 參數、前文最多 2 字、字表 10,351 id、int8。
   - 現行 v1.4 版（SJ-SR-11-31M）：**8 層、d=512、8 頭、ctx=64、62 字前文、字表 10,379 id、30,566,912 參數、檔案 30,927,940 bytes、per-row symmetric int8 + f32 scale、`[BOS] + key + candidate + [EOS]`、SJTL0007（`[SEP]`/`[EOS]` flags=3、宣告 L=62、政策鍵門檻 K=4）**。
   - **不吃注音／拼音碼**：只看候選字串與前文（論文 v0.7 明寫「看不到讀音」）；碼到候選的合法集合由解碼器／詞庫負責。
   - 只讀游標前最多 62 個字元；密碼欄／安全輸入停讀前文與停學。
3. **融合與閘門**（論文 v1 公式）：
   - `f_i = ng_i + α × ll_i + (ℓ_i − ℓ_0)`；`ll_i = Σ log10 Pθ(candidate chars | [BOS], key, previous candidate chars)`；候選 ≤8 右側 pad 一次 forward、只有 1 候選不重排。
   - 解碼器 top1 與 top2 分差 ≥ τ → 跳過重排；否則 j = argmax f_i，同分取解碼器名次；只在 `f_j − f_0 ≥ δ` 改選 j，否則維持第一。
   - 遮罩保護手動加詞／常用詞（當前政策鍵門檻 K=4）；α/τ/δ 三檔（保守／標準／積極）現行聊天／書面相同：`1.2/2.0/0.5`、`1.4/3.0/0.0`、`1.6/3.5/0.0`。
   - 模型檔綁定 `bigram.sjlm`與`kn.sjkn` SHA-256；不符拒絕載入、退化解碼器。τ/δ 是選定分差，不是校準機率。
   - 論文 v0.7 另有口語表軟閘門融合與個人學習項；現行 `colloquial.sjlm` 已退役。
4. **訓練**：
   - v0.7 論文：從頭 cross-entropy 1 epoch（36,005 步）＋續訓 3,000 步；語料 4,432,866 句／42,814,742 漢字（公開來源）。
   - 現行 SJ-SR-11-31M：改用**知識蒸餾＋權重平均（soup）**訓練，綁定新 n-gram 模型；訓練文字：中文維基、Common Voice zh-TW、Tatoeba、gpt-oss-120b 台灣口語合成、g0v Slack `#rand0m`、OpenSubtitles v2018 繁中字幕、台灣政府公開法規／公報、公開論壇／部落格／新聞；不含私人對話、檔案不含原文。
   - 程式碼 Apache-2.0、模型 CC BY-SA 4.0、論文 CC BY 4.0。
5. **評測與方法論**：
   - 論文 v1 三個問題／主要發現：進步來自**語域對的訓練文字**與**重排分數的融合方式**，不是更大神經部件；更大的重排模型、長前文、listwise 目標、蒸餾目標、LLM judge 在 v0.7 都沒過事前門檻；同配方重訓兩模型在聊天集交換 65–100 列、淨值 ±12 內（雜訊底線）；13 次預先登記確認 8 成立 5 不成立；選值集偏樂觀；改用寬鬆／嚴格判準的影響。
   - 官方 how／benchmark：dev302 含重排 97.4% vs 無重排 90.4%；真 App 連打 5,700 題 v1.4：無前文 92.2%、給前文 93.3%、換注音打法 92.4%；記憶體核心 16.5 MiB（真 App phys_footprint 27.8 MiB、停手 15.1 MiB）；每鍵到畫面不再變 p50 0.25／p95 1.03／p99 11.82 ms（最慢 1% 主要語意重排）；Linux 會意重排 p50 15 ms。
   - **試過沒出貨**：本機大模型重排（p95 510–640 ms > 300 ms 門檻）、更大字元模型（聊天判讀未勝）、維基台灣正體轉換重建 LM（無顯著、還打錯回報句）、貝氏記憶、再/在專用分類器、只用口語語料重訓（未超雜訊）。
6. **另外**：Project Key（MIT）為獨立 C++ 實作，採同型 8L/512d/ctx64 字級重排 model、62 字跨逗號前文、`tau/delta` 閘門與 64 字重現加分，模型約 29.7M，使用 Gemma 4 E4B 等蒸餾/微調（依善解公開的 project-key 對照報告，屬第三方資料：<https://bopomola.dev/project-key>）。

### 2.2 對 Yabomish #128 的直接參考
可借鏡：解碼器決定合法候選、字級 LM 只重排前 k 名、不生成新字、融合＋margin gate、逾時／模型不可用退回、保護手動／個人詞、模型與 n-gram 版本 hash 綁定、嚴格凍結評測與負面結果揭露。
不能直接照搬：善解是「注音音節→詞庫路徑→字級候選重排」，模型不吃碼；Yabomish 是混合 CIN 全碼／通用詞快拼／個人快拼／快捷碼，需要 provenance-aware gate，且通用未見快拼仍需自己的資料集與 baseline。
