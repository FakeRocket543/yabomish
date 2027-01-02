# 2027-01-02 #128 研究報告：通用未見快拼的 Transformer 選項、方法論與論文

> 對應 issue #128「評估：僅『通用未見快拼』可選擇性引入 Transformer；其餘維持字典＋規則」。
> 本報告先收集其他輸入法／模型的方法論與論文，提出可實驗路線與決策門檻；**本輪不先改產品程式碼／不預設引入模型**。所有外部數字為公開資料，尚未在 Yabomish 自己的語料與介面上重現。

## 0. 結論摘要（先看這裡）

1. **方向與 #128 假設一致，但需要更嚴格的「門控」**：多個 2022–2026 專案都發現 Transformer 只適合「解碼器拼裝／縮寫造成的高歧義候選重排」，對字典精確命中反而常掉分；因此應只做**按需、可選、限通用未見快拼候選**，且模型不可用／逾時就回字典順序。
2. **先做小型字級 reranker，而不是大型通用 LLM**：
   - metasequoia（水杉）4.25M（4.5 MB）單執行緒 4.2ms、25M（25.5 MB）22.9ms 一次決策，在 6,317 條帶上下文例中有上下文整句 81.9%／87.0%，而 Qwen 0.5B–2B 需 0.6–1.7 GB、GPU 27–101ms，且小樣本名次多落在雜訊。
   - 但 2026-12 新資料顯示：在更大有上下文評測上，4.25M/24.9M 明顯落後含章／知意／Qwen（詞全拼 90.9% vs 92.3–94.1%，只打聲母 74.1% vs 77.9–79.0%）；所以「小模型一定夠」也不能先驗假設。
   - 0c D512（32.6M，ONNX f32 131 MB／q4 86 MB）在 6,000 例封存注音測試 86.03–86.13% vs 統計引擎 76.87%；但需外部候選、必須重新校準 fusion 權重與 margin。
   - arXiv 2612.23074（2026-12）示範把手機拼音 reranker 壓到 0.14ms/鍵、338 KiB neural heap，證明「夠快」要靠專用 C/C++＋mmap＋INT8＋log-Z head 等工程，不是把大模型搬進來。
3. **最便宜且應先量的是 deterministic baseline**：上下文 n-gram／快取詞頻／個人表／候選數與邊際門檻；若 baseline 已能取得大部分收益，就不值得付模型成本。
4. **路線建議（見 §6）**：先離線做「通用未見快拼」凍結評測與 baseline（不 ship 模型）→ 以 open 小模型（首選 metasequoia 類小巧 char reranker 或 0c D512 僅作研究對照）量增益／損害／延遲／體積 → 只有達門檻才做可選 on-device 實作；預設仍全 deterministic。

---

## 1. 其他輸入法與模型的方法論

### 1.1 0c-ime（靈犀注音）／Funmula D512
- **流程**：詞庫建詞圖 → unigram/bigram + Viterbi 取 N-best（前 8 名）→ 因果 Transformer decoder 以「已確認前文（最多 64 字）＋注音＋候選」重排 → 個人詞庫 → Tab 補全；模型失敗或 >100ms 退回統計排序。
- **模型**：D512 causal decoder，8 層、hidden 512、8 heads、FFN 768、約 3,261 萬參數；從隨機初始化自訓，語料 1.245B 漢字新聞／財經（技術報告）；另有雙向 encoder 補標點。
- **融合方式（公開模型卡）**：`fused = engineScore + w × modelScore`（w=2, τ=0）——只有另候選最高且超過引擎預設 margin τ 才覆蓋；若候選含字表外字則保留引擎預設。支援 2–32 音節、≤16 候選、前文 64 字、可選聲調（tone-optional）。
- **部署**：ONNX CPU；f32 約 131 MB，4-bit q4 約 86 MB（Android 實測 private RSS +45 MB vs f32 +153 MB）；量化對整句正確率 −0.03pp（全聲調）／−0.38pp（不打聲調）。
- **評測**：6,000 例事前凍結新聞測試，32.6M 86.03–86.13% vs 統計引擎 76.87%、Chewing 64.20%、McBopomofo 67.17%；但作者明示「現有評測未量化真人打字省下的時間」，公開模型操作點與封存測試操作點不同，換引擎需重校準。
- **對 Yabomish 的啟示**：分數融合＋margin gate＋fallback 是可直接借鏡的介面；但它是注音音節→多字句，不能直接拿來替換嘸蝦米快拼（候選單位、碼與字表不同）。

### 1.2 metasequoiaime/chinese-ime-lm（水杉）＋ MSIME
- **兩路線同一評測**：n-gram（KenLM + Viterbi）與字級 Transformer 重排，用同一套 `eval/` 比；Apache-2.0 的 Rust `chinese-ime-lm`／C ABI `chinese-ime-lm-ffi`／Rime 外掛可獨立於 GPL-3.0 主 repo 取用；模型權重 Apache-2.0，訓練語料用可再分發 C4（ODC-BY）＋LCCC（MIT）。
- **關鍵發現（方法論最重要）**：
  1. **重排不是普遍有益**：引擎「詞典對整個鍵的精確命中」2,052 例中，引擎 top-1 71.9%，重排後最好只有 69.0%；而詞圖／回退解碼器拼裝的 37 例由 0% → 18.9%。作者掃過 25 組權重，沒有任何一組比「詞典首选就別動」更好。
  2. **必須由引擎提供兩個事實 gate**（crate 自己猜不出來）：
     - `answers_key`：此候選是否覆蓋整個輸入鍵（不是「等長」；`xian`→「現」與「西安」都覆蓋全鍵）。
     - `trusted_dictionary_hit`：是否為可信詞典命中且非輸入糾錯產物（`corrected_from` 為空）。
  3. **只 fuzz 整句不夠**：重排只能在引擎已拼出的讀法裡挑；整句集 gold 在候選池內比例上限 92.9%，40 條可判例中模型救回 10–11 條但小模型也弄壞 0–2 條。**救回 vs 弄壞要分開報**。
  4. **規模與雜訊**：最初 52 條無上下文池，10 個打分器（自訓 4.25M/24.9M、Qwen2.5-0.5B/Qwen3-0.6B/Qwen3.5-0.8B/2B、含章通變/知微、知意）命中 48–52 條，McNemar 多數 p>0.05；要檢出 1–2pp 差異需 1,000–近萬條（分歧率 6–12%）。且 60 條整句裡 12 條以 `ta` 開頭（他/她）無上下文不可判，暴露評測集設計問題。
  5. **擴大 6,317 條帶上下文（sentences-ctx-v1）**：有上下文整句 1,196 條，4.25M 81.9%、24.9M 87.0%，含章 91–92%、知意 93.5–94.6%、Qwen 96.2–97.7%（與 24.9M 多數 p<0.0001）；詞全拼／只打聲母／混打：24.9M 90.9／74.1／81.8%，知意 93.5–94.6／78.0–79.0／85.2–85.8%，Qwen 93.0–93.8／77.9–78.6／85.2–86.1%。無上下文 435 條整句差距多不顯著；模型 24.9M 在無上下文上與含章知微、知意、Qwen 0.5B/0.8B 分不開，但小樣本不能證明「一樣好」。
  6. **上下文對「縮寫」特別重要**：同批 24.9M 拿掉上文，詞只打聲母掉 +34.4pp（有上文 74.1% vs 無），混打 +23.5pp，全拼 +8.8pp；與 #128「通用快拼才需要上下文」高度吻合。
  7. **延遲**：4.25M 有上下文一次決策 24ms、24.9M 241ms（參考實作單執行緒，Rust），知意／含章 8–13ms；4.25M 無上下文批量後 4.2ms、按鍵路徑早先 p95 8.6ms（MSIME e6b494 / 60句1320鍵 2.9–3.0ms）。模型體積 4.5MB（4.25M）／25.5MB（24.9M）；另有 keystroke 專用 ONNX 8.2MB（6x256，90.4% 有上下文）／30.8MB（8x448，91.9%）。
  8. **模型格式/整合**：`lm_step` ONNX 圖可把上屏上文編進 cache，每次按鍵只算新增前綴；Rime 插件可依 gate 重排當前分段。
- **對於 Yabomish #128 的直接映射**：`answers_key` 可對應「快拼碼是否完整覆蓋、是否為完整 CIN 碼」；`trusted_dictionary_hit` 可對應「是否命中原字表精確字／個人快拼表／快捷碼」；與 #84 Tier 1–6 的邊界幾乎一致。

### 1.3 青簡（含章·通變／知微）、知意（Zhiyi）
- 由 metasequoia 同一池量測（不代表各自端到端）：含章·通變只看拼音、不讀前文，模型 46MB、GPL-3.0-or-later；含章·知微讀前文不看拼音，56MB、GPL；知意讀前文＋拼音、一次 forward 給整頁打分（encoder + 選詞頭，非逐候選 LM），L12 safetensors 162MB／int8 ONNX 84MB＋34MB 分詞表，Apache-2.0。
- 在 6,317 例有上下文上表現最強一梯隊（見 §1.2 表）；代價是體積／分詞表、且各需自己輸入法候選配套。
- 對 Yabomish：知意的「一次 forward 整頁候選」比逐候選 causal LM 更適合 10–20 個候選的快拼池；但模型較大且以拼音為輸入，跨到嘸蝦米需重訓／蒸餾與校準。

### 1.4 Jueju-25M（絕句）
- 25M 參數、8 層/8 頭/寬 448、字級 vocab 12288；由水杉 8x448 預訓練權重熱啟動，用 122B 級 Qwen 老師的 33.4 萬條逐候選軟標籤（CE+KL 蒸餾）＋6 萬真實句首樣本訓練，再 weight-soup 0.7/0.3。
- 模型卡（Apache-2.0）：uint8 ONNX 生產件 CPU 實時；報告 frozen-178 77.0→78.7、官方 52 題 51/52、ctx-v1 有上文 94.0→94.5、詞級句首 hard 邊際 35.3→45.4；已知邊界「句首一次性長輸入」全體候選模型都不及原廠（85.1 vs 89.7）。
- 方法論：**蒸餾是縮小模型的可行路徑，但需要老師模型、合成資料與嚴格 hold-out；不能只用蒸餾數字當產品保證**；且其資料分佈與 Yabomish 快拼不同。

### 1.5 通用 LLM 選項：Qwen3-Reranker、Gemma 3 270M 等
- **Qwen3-Reranker-0.6B**：0.6B 參數、100+ 語言、32K context，可用 MLX 4-bit（HF 約 259MB 級）或 CoreML int8 量化；metasequoia 量測 Qwen2.5-0.5B/Qwen3-0.6B/Qwen3.5-0.8B/2B 在 52 條無上下文池命中 42–50/52，但權重 278MB–1.7GB、GPU 27–101ms，且首 token 計分方式會讓命中在 45–52 間跳動，排序品質在小樣本無顯著優勢；有上下文時大 Qwen 96–98% 很強，但成本非 on-device 鍵盤可接受。
- **Gemma 3 270M**（2025-08 Google，270M，32K context）：可作超小 on-device base 或蒸餾學生／老師研究，但非輸入法專用、未見候選重排微調，不能假設 zero-shot 就優於專用小模型。
- **Apple Foundation Models**：Yabomish 已有可選 AFM（macOS 26+，系統本機模型）；可作為 zero-shot reranker／蒸餾老師候選，但 OS 版本限制、無法自訂 logit 校準，對「全使用者、deterministic fallback」不宜作唯一方案。
- **建議**：通用 LLM 不直接 ship；可做 teacher（蒸餾）或研究對照。

### 1.6 傳統統計／詞典型輸入法（RIME、libchewing、 McBopomofo、新酷音）
- **RIME/librime**：編譯詞典（prism）＋片語／用戶詞典＋查詢；現有社群可透過 `integrations/rime` 插件接神經重排（APACHE 參考實作），核心仍是字典與 n-gram；不是內建 Transformer。
- **libchewing**（新酷音）：2026-06 issue #835 明說現有 dictionary/conversion engine 難以擴充 bigram/LM rescoring；計畫 v0.14 改 m-A* phrase lattice＋bigram rescoring／15M 參數小 LM、靜態 phrase/dict/lm + `user_vocab.bin`/`user_history.bin` ring buffer/`user_freq.txt` 用戶可改詞頻。代表連傳統注音也先補 n-gram/可編輯個人詞頻，才考慮小模型。
- **McBopomofo（小麥注音）**：以 BPMFBase/BPMFMappings 片語詞典與 bpmfvs 異體字資料庫為主；0c 封存測試中首選正確率 67.17%（統計時代），沒有走 Transformer 內建（至少公開資料未見）。
- **共同方法論**：字典精確命中＋詞頻＋可檢視使用者詞典是低成本強 baseline；模型應是 gated rescoring，不是取代詞典。

---

## 2. 論文與技術報告清單（方法論重點）

| 文獻 | 年份 | 方法摘要 | 對 #128 的意義／限制 |
|---|---|---:|---|---|
| **0c/Funmula D512 技術報告**「Small Transformers for Context-Aware Zhuyin Candidate Reranking and Punctuation Restoration」Dewei Yen, 2026-10-08 | 2026 | 1.245B 漢字自訓 causal decoder；前文+注音+候選重排；19.8M/32.6M；封存 6,000 例 86.03–86.13% vs 統計 76.87% | 同為注音、不同輸入碼；示範 calibration、overrides harmful、frozen test、CPU/ONNX；不能直接當嘸蝦米快拼證據 |
| **Sub-Millisecond Causal Transformer Reranking for Mobile Pinyin Input** arXiv:2612.23074 (Mike Sun) | 2026-12 | C++17+ARM NEON，mmap 唯讀權重、INT8 GEMM、log-Z regression head 取代 vocab softmax、跨鍵 KV cache；0.14ms median/keystroke、0.29ms end-to-end、338KiB neural heap；對 contrastive polysemous set Top-1 +21.37pp vs equal-budget dual-encoder；Viterbi 分桶降低 88.9% clean-phrase false correction | 證明可做到超低延遲，但需專門推論工程與硬體優化；方法可借鏡「不要把 vocab-wide softmax 當推論路徑」 |
| **Exploring and Adapting Chinese GPT to Pinyin Input Method** Tan et al., ACL 2022 (acl-long.133) | 2022 | frozen GPT 在 perfect pinyin SOTA，但**含縮寫拼音時大幅下降**（縮寫→多種全拼→大量漢字）；以 pinyin 豐富 context＋訓練優化改善；釋出 15 領域 270K 實例 | 直接支持「縮寫才最難、需要上下文」；也警告單純把全拼模型拿來縮寫會壞 |
| **PERT: A New Solution to Pinyin to Character Conversion Task** Xiao et al., arXiv:2205.11737 | 2022 | 雙向 Pinyin Encoder Transformer；與 n-gram 以 Markov 框架結合；外部字典解 OOD | 「神經＋字典/n-gram 混合」而非純端到端；與 gate/fallback 思路一致（僅讀摘要，細節待全文） |
| **Generative Input: Towards Next-Generation Input Methods Paradigm (GeneInput)** Ding et al., Findings ACL 2024 (findings-acl.218) | 2024 | prompt 統一多輸入場景/輔助功能，RLHF-IME 利用用戶回饋；Full-mode key-sequence→characters SOTA | 大型生成式路線，成本/確定性/個人化可控性與 #128 前提相反；可作遠期對照，非近期 on-device 方案 |
| **Alignment-Based Decoding Policy for Low-Latency and Anticipation-Free Neural Japanese IMEs** Sarhangzadeh & Watanabe, Findings ACL 2024 (findings-acl.479) | 2024 | 以 simultaneously MT 靈感，按詞邊界解碼對齊前綴，降低 kana-kanji 神經解碼延遲、避免 anticipation | 與即時輸入延遲議題直接相關；顯示 neural IME 需要串流/低延遲策略，不能只看離線 top-1 |
| **Improve Japanese Input Method by Re-rank Candidate Words** ANLP 2021 (D8-3) | 2021 | 以 Two Stream Encoder（TSE）重排日文輸入候選，編碼 Hiragana 序列與詞序列/候選關係 | 與本議題同型：rerank 而非生成；早於 LLM 熱潮的小模型 reranker 先例 |
| **Improve ... 浅いデコーダを持つ文字単位エンコーダ・デコーダモデルによるニューラルかな漢字変換の高速化** 馬場哲晃, Jxiv preprint 2026-11-02 | 2026 | 字元級 encoder-decoder＋淺 decoder 加速 neural kana-kanji（喉預覽） | 最新同類工作；顯示 latency 仍是核心瓶頸（僅讀摘要） |
| **Chinese Spelling Correction: A Comprehensive Survey...** arXiv:2502.11508 | 2025 | CSC 從預訓練模型到 LLM 的綜述；整理 benchmark 與限制 | 校訂（CSC）是另一任務；其字形/音近錯字資料與嘸蝦米「差字根、漏碼、順序」不同；支持 #128 不用 Transformer 做 CIN typo correction，而不是把 CSC SOTA 當快拼方案 |
| **CHIME: An Efficient Error-Tolerant Chinese Pinyin Input Method** IJCAI 2011 | 2011 | 錯誤容忍拼音輸入，候選錯誤模型/lattice＋高效解碼 | 傳統編輯距離/字典錯誤容忍的經典；可作為 typo baseline 參考 |
| **Effects of Language Modeling and its Personalization on Touchscreen Typing Performance** CHI 2015; **Language Model Personalization for Improved Touchscreen Typing** Interspeech 2023 | 2015/2023 | 快取式/個人化 n-gram 語言模型提升觸控鍵盤輸入 | 個人化可由 cache n-gram/詞頻做到，不需模型；支持 #128 用可編輯詞典/詞頻 |
| **HuoziIME: An On-Device LLM-Enhanced Input Method for Deep Personalization** ACL 2026 demo | 2026 | on-device LLM、層級記憶、個人化 post-training、系統優化 | 代表「LLM 深度個人化」研究方向；但成本/可解釋性與 #128「個人化用字典即可」形成對照；值得長期追蹤但非快拼 rerank 首選 |

* 另列：`metasequoiaime/chinese-ime-lm` README/measurements 非論文但提供目前最完整的開源 IME 評測方法與與 Qwen/含章/知意對照；`Funmula/0c-sequence-d512` model card 提供融合與部署細節。

---

## 3. 把其他家方法濃縮成可行的 Yabomish 方法論

### 3.1 任務切分（依 #128）
- **A. 確定性路徑（預設）**：Tier 1 使用者快捷碼／user snippet、Tier 2 builtin/plugin snippet、Tier 3 pin、完整 CIN 精確字、個人快拼字典（`word_quick_personal.tsv`）→ 全部字典／規則決定，**模型不得覆蓋**。
- **B. 可選模型路徑（僅通用未見快拼）**：當且僅當：
  1. 目前組字是 3–5 碼快拼（非完整 CIN 唯一對應、非快捷碼／snippet／pin／個人快拼命中）；
  2. 通用 `word_quick.tsv` 在此碼有 ≥2 個**完整覆蓋整個碼**的候選（排除只覆蓋前綴或預測補全）；
  3. 字典／個人表排序的邊際信心低（例如 top1 與 top2 無個人 boost／無強詞頻差距），或候選數／同碼分數超過門檻；
  4. 有可用的前文（已送出最近 32–64 字；隱私：僅本機、不寫 log、密碼／安全欄位不傳）；
  5. 模型可用、在延遲預算內（例如 p95 ≤ 16ms 或使用者可接受門檻），否則立即回 deterministic 順序。
- **C. 其他功能不接模型**：typo 修正用編輯距離＋碼表規則＋詞頻；聯想用 n-gram＋cache；個人化用可編輯詞典／詞頻／holdout。

### 3.2 候選事實與 gate（借鏡 metasequoia）
- 在 #84 `CandidateItem` 增加／投影出引擎已知的純事實：
  - `answersWholeKey`：是否完整覆蓋目前快拼碼（不可用「字數等長」近似）。
  - `isTrustedDictionaryHit`：是否來自完整 CIN 精確詞典／個人快拼表／使用者明確定義，且非 typo 糾正產物。
  - `source`（personal vs generic）、`baseRank`、`baseScore`（若表有 corpus score）。
- Resolver 只在 Tier 5 的 generic 子集合上呼叫 reranker；任何失敗（模型未載入、OOV、NaN、逾時、安全輸入）保留原序；不可改變縮短組字／提早有候選的行為。

### 3.3 模型候選（先研究，不先 bundle）
| 選項 | 優點 | 缺點／風險 | 定位 |
|---|---|---|---|
| **metasequoia char reranker 4.25M/25M（Apache-2.0，Rust/C ABI）** | 4.5/25.5MB、CPU 單執行緒 4.2/22.9ms（無上下文批量；有上下文 24/241ms）；有 gate 設計、Rime 插件參考、可獨立授權 | 為拼音整句／選詞訓練，嘸蝦米快拼需重評／可能重訓；C ABI 需 Swift 橋接；有上下文 24ms 已超 16ms 目標 | 首選研究對照／可蒸餾起點 |
| **metasequoia keystroke reranker 8.2/30.8MB ONNX** | 專為按鍵路徑與上下文 cache 設計；有上下文 90.4/91.9% | 需 ONNX Runtime（違反目前零依賴）、仍拼音 domain、30.8MB | 若 go 的神經工程參考 |
| **0c D512（MIT，ONNX f32 131MB／q4 86MB）** | 完整報告、tone-optional、融合 margin；公開模型卡與操作點 | 32.6M/體積大、注音音節約束、需校準；ONNX Runtime；4-bit 需 ORT contrib | 方法對照／蒸餾老師參考，不直接 ship |
| **Jueju-25M（Apache-2.0）** | 蒸餾後 25M 實測與 0c/青簡同梯；方法可複製 | 依賴 122B 老師與 33.4 萬軟標籤；句首長輸入邊界差；需 hold-out 重評 | 蒸餾 recipe 參考 |
| **含章/知意（GPL/Apache）** | 帶上下文最強；知意一次整頁打分適合快拼池 | 46–162MB＋分詞表；GPL（含章）；拼音域 | 品質上限／teacher 對照 |
| **Qwen3-Reranker-0.6B 等通用 LLM** | 多語、可 zero-shot/蒸餾老師、生態完整 | 278MB–1.7GB、27–101ms GPU、小樣本無顯著優勢、prompt 敏感 | 只作 teacher／研究對照 |
| **Gemma 3 270M** | 270M 小 base、32K context | 非 IME 專用，zero-shot 未驗證 | 蒸餾學生／研究 |
| **自訓 tiny Transformer（<10M）** | 可完全配合嘸蝦米快拼碼／字表、可能最小 | 需乾淨語料、授權、訓練與校準、維護成本；不先做 | 等 open 模型證明可行但 domain 不合再考慮 |

### 3.4 評測設計（必須先做，否則不能決定路線）
1. **資料**：
   - 主集：從合法可再分發／自建語料構造「上下文 + 快拼碼 + 通用候選池 + gold」，按 3/4/5 碼、2–4 字詞、單/多候選分層；避免用私有使用者資料；若用個人語料只在本機 hold-out。
   - 對照切分：generic word-quick 池 vs personal 表命中 vs 完整 CIN 命中 vs 快捷碼／snippet／pin（後四者應 0 模型覆蓋）。
   - 排除拼音不可判（如無上下文他/她）與 gold 不在候選池的案例；保留「模型救不到」比例報告。
   - 規模：依 metasequoia 權力分析，2pp 差異需 ~1,100–2,400 例，1pp 需 ~4,700–9,400 例；至少先做 1,500–2,000 高品質案例，重要決策用 5,000+。
2. **Baseline（全部先跑）**：
   - B0：目前 Tier 5 base order（corpus score／human frequency）。
   - B1：B0 + 上下文 char bigram/trigram／cache 詞頻 boost（KenLM 或自建小型 n-gram；可完全 Swift/C 實作、無模型）。
   - B2：B1 + 個人表 boost（已有 #83）。
   - 所有 baseline 與 neural 用同一 gating 與同一候選池。
3. **Metrics（分開報，不可只報 top-1）**：
   - Top-1／Top-4 整句與選詞命中率（附 Wilson 95% 區間、McNemar 配對 p 值）。
   - **Rescued vs Harmed**（原本 deterministic 對、模型改壞的數量）與 net gain；override rate；模型 rejected by gate 比例。
   - 按 code 長度／候選數／有無上文／領域分層。
   - Latency p50/p95/p99 per keystroke/rerank；冷啟動／模型載入；RSS / 磁碟大小；電池/CPU（若能量量測）。
   - 模型校準：margin τ、w 掃描；OOV fallback 比例；安全輸入不回傳前文。
   - 個人化 hold-out（避免 train/test 洩漏；#83 已有 split 教訓）。
4. **凍結協議**：先寫下成功門檻與資料切分再讀測試結果；只評一次或預先登錄變更；不得事後改池／改等長 gate。程式與資料版本 SHA 記錄。

### 3.5 建議的決策門檻（草案，可在 #128 討論調整）
- **Go（才做可選模型實作）**：
  - 在 ≥1,500 條 generic-unseen word-quick hold-out 上，相對 B1 或 B2 baseline，Top-1 淨提升 ≥ 3pp 且 Rescued/Harmed ≥ 3:1；或 Top-4 提升 ≥ 5pp；
  - p95 決策延遲 ≤ 16ms（Apple Silicon，不含模型首次載入）且模型磁碟 ≤ 30MB（或可下載且預設不啟用）；或符合使用者在 #128 指定門檻；
  - 0 個 Tier 1/2/完整 CIN/個人表被模型覆蓋；安全輸入零外洩；fallback 100%。
- **No-go（維持 deterministic）**：B1 n-gram/cache baseline 已取得大部分增益、或模型淨增益 < 2pp、或「弄壞原本對的」>「救回」的 1/3、或延遲／體積超標、或需要不合法語料／不透明授權。
- **灰色地帶**：先做 macOS 專用可選下載模型，預設關、只在通用未見快拼時提示啟用；保留一鍵關閉，不進 core bundle。

---

## 4. 與 #128 原始判斷的對照
| #128 假設 | 公開資料是否支持 | 備註 |
|---|---|---|
| 只有通用快拼值得 Transformer | **部分支持** | metasequoia 明確顯示字典精確命中重排會掉分，模型價值只在解碼器拼裝候選；0c 亦只做候選重排；但「通用未見快拼」仍未有直接公開 benchmark，需 Yabomish 自建 |
| 個人快拼查表即可、不需模型 | **支持** | 傳統 IME 用戶詞典/詞頻/cache 文獻；metasequoia gate trusted dictionary；Yabomish #83 已做個人表 rerank 且可 hold-out |
| typo 修正用編輯距離＋字典＋詞頻 | **支持方向** | CHIME 等錯誤容忍拼音、CSC survey 是另一任務；嘸蝦米四碼錯誤型態（漏碼／順序／字根）更適合編輯距離＋碼表規則；尚需自家 eval |
| 聯想用 n-gram／詞頻／近期詞 | **支持** | 觸控鍵盤個人化 n-gram 文獻、libchewing 先補 bigram/LM；HuoziIME 代表 LLM 個人化方向但成本高 |
| 模型失敗要 fallback、確定性保留 | **支持** | 0c 100ms 逾時退統計；metasequoia gate；arXiv 2612 Viterbi buckets 降誤修 |
| 小型模型就夠／通用大模型不一定好 | **需保留** | 小樣本 52 題看似無差，但 6,317 上下文例顯示 4.25M/24.9M 顯著落後知意/含章/Qwen；需自建評測選型，不能只看體積 |
| 「對已經打得很快的人，答案可能是否定的」 | **合理但未量化** | 0c 報告明示現有評測未量真人省時；Yabomish 應以真實任務省鍵數與主觀干擾／override 成本做決策 |

## 5. 建議下一步（在決定實作前）
1. **在 #128 先鎖定評測規格與 Go/No-go 門檻**（依 §3.4–3.5；可先在 issue 討論）。
2. **建 baseline 與資料集的離線 PoC（不 ship 模型）**：
   - 以 #84 CandidateItem 的 `source/generic/personal/exact` 與 `answersWholeKey` 抽候選池；
   - 用現有 `word_quick.tsv`、語料與合成輸入（或編輯距離模擬前文）建立 1,500+ 案例；同時做 B1 上下文 n-gram/cache baseline；
   - 報告 rescued/harmed、top-1/4、延遲與 gate 拒絕率。
3. **模型對照實驗（離線、獨立 harness）**：
   - 先測 metasequoia 4.25M/25M（Rust/C ABI）或 ONNX 小模型在 Yabomish 候選池上的 domain shift；再視需要測 0c D512 q4、Jueju-25M、Qwen teacher；
   - 只用官方授權清楚的權重／語料；記錄 SHA、授權（Apache-2.0/MIT）與資料來源。
4. **只有在 Go 門檻達成才開實作 issue**（可選下載、預設關、按需、fallback、無 Apple 版本/零依賴衝突方案：CoreML 或內嵌 C/C++ 小推論器需另評）。
5. 若不達門檻：把 B1 上下文 n-gram/cache 與 #83 個人表做好，正式結案 #128 為「不做 Transformer、維持確定性」。

## 6. 來源清單（本報告查閱；2027-01-02）
- 0c-ime repo：https://github.com/0c-biggo/0c-ime
- 0c 技術頁：https://0c.biggo.com/technology/
- 0c D512 技術報告：https://0c.biggo.com/research/d512/ （PDF `paper-v1.pdf`，CC BY 4.0）
- `Funmula/0c-sequence-d512` model card：https://huggingface.co/Funmula/0c-sequence-d512
- metasequoiaime/chinese-ime-lm：https://github.com/metasequoiaime/chinese-ime-lm
- metasequoia measurements：https://raw.githubusercontent.com/metasequoiaime/chinese-ime-lm/main/docs/measurements.md
- Jueju-25M model card：https://www.modelscope.cn/models/Luke6B/jueju-reranker
- Qwen3 Embedding blog：https://qwenlm.github.io/blog/qwen3-embedding/
- `Qwen/Qwen3-Reranker-0.6B`：https://huggingface.co/Qwen/Qwen3-Reranker-0.6B
- Gemma 3 270M 公告：https://developers.googleblog.com/introducing-gemma-3-270m/ ；model card：https://huggingface.co/google/gemma-3-270m
- ACL 2022 Tan et al.：https://aclanthology.org/2022.acl-long.133/
- arXiv PERT：https://arxiv.org/abs/2205.11737
- ACL 2024 GeneInput：https://aclanthology.org/2024.findings-acl.218/
- ACL 2024 Japanese IME alignment decoding：https://aclanthology.org/2024.findings-acl.479/
- ANLP 2021 Japanese rerank TSE：https://anlp.jp/proceedings/annual_meeting/2021/pdf_dir/D8-3.pdf
- arXiv 2612.23074 Sub-Millisecond Causal Transformer Reranking：https://arxiv.org/abs/2612.23074
- arXiv 2502.11508 Chinese Spelling Correction survey：https://arxiv.org/abs/2502.11508
- CHIME IJCAI 2011：https://ijcai.org/proceedings/2011/0424.pdf
- libchewing issue #835：https://codeberg.org/chewing/libchewing/issues/835
- McBopomofo Data README：https://raw.githubusercontent.com/openvanilla/McBopomofo/master/Source/Data/README.md
- HuoziIME ACL 2026 demo：https://aclanthology.org/2026.acl-demo.32/
- Yabomish 既有報告：`docs/audits/20270102-0c-ime-comparison.md`、`docs/audits/20270102-unified-candidate-pipeline.md`、`docs/audits/20270102-personal-word-quick-mvp.md`、`docs/audits/20270102-mixed-structure-and-bopomola.md`（混合結構與善解模型做法補充，2027-01-02）
