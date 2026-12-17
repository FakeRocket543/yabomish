# LangGraph／LangChain／GraphRAG 在 Yabomish 的應用評估（2026-12-17）

> 調查基準：三路子代理 web 研究（官方文件/PyPI/GitHub releases，2026-12 現況）＋本專案程式盤點。結論分「框架事實」與「對本專案的推論」兩欄，推論標 [推論]。

## 0. 一句話結論

三個框架都**不建議作為產品本體依賴引入**（Swift 離線輸入法、無 Python runtime 是硬約束）；但它們的概念分別對應專案三個不同層次的可借鏡設計：

| 層次 | 框架 | 借鏡概念 | 落地形態 |
|---|---|---|---|
| 執行期 AI 橋接 | LangGraph | 狀態機＋中斷續跑（interrupt→候選窗選擇→resume） | Swift 手刻最小狀態機（不落盤），或 Hermes 後端改 LangGraph server（loopback） |
| 開發期工具鏈 | LangChain | middleware 式前後處理鏈、provider 抽象 | 僅 Python 建置腳本層借鏡；bridge 協定不變 |
| 建置期語料 | GraphRAG | 實體圖＋社群分析（Leiden） | 在既有 wiki KG 管線上擴充（離線、建置期），**不進執行期** |

## 1. 三框架現況速查（框架事實）

### 1.1 LangGraph

- 版本：`langgraph` **1.3.4**（2026-12-16）、`langchain` 底層；核心 MIT，**Agent Server（`langgraph-api` 0.20.4）為 Elastic License 2.0＋license key**，standalone 需 PostgreSQL＋Redis。
- 核心原語：StateGraph（State＋Nodes＋Edges＋reducer channels）、super-step（Pregel）排程、checkpointer（thread_id 主鍵，逐 step 快照＋fork/time-travel）、Store（長期記憶）、`interrupt()`＋`Command(resume=)`（HITL）、durability mode。
- 部署：`langgraph dev`（本機 SQLite）、Docker standalone（K8s/Helm 推薦）、Cloud/BYOC/Hybrid。客戶端 SDK 只有 Python/JS，Server 為 REST＋SSE。
- v1.0（2025-10-22）起穩定化：`create_react_agent` deprecated 遷往 LangChain；最低 Python 3.11。
- 來源：https://github.com/langchain-ai/langgraph/releases 、https://docs.langchain.com/oss/python/langgraph/overview 、https://docs.langchain.com/langgraph-platform/deploy-standalone-server

### 1.2 LangChain

- 版本：`langchain` **1.7.0**、`langchain-core` 1.9.5（2026-12-14），皆 MIT；`langchain-classic` 1.1.0 僅安全性維護；LangSmith 為商業 SaaS。
- 定位轉變：v0 的 chain 組合框架 → v1 的 **agent harness**（`create_agent` 唯一主入口，建在 LangGraph 之上）；客製化核心改為 **middleware**（`before_agent`／`before_model`／`wrap_model_call`／`wrap_tool_call`／`after_model`／`after_agent`），內建 Summarization／PII／HumanInTheLoop middleware；結構化輸出、持久化、串流、HITL 由 LangGraph 提供。LCEL/Runnable 退居次線。
- 生產案例：Stripe Kai、Toyota NA、Rippling、Workday（皆雲端企業 agent）。
- 來源：https://docs.langchain.com/oss/python/releases/langchain-v1 、https://pypi.org/project/langchain/ 、https://www.langchain.com/customers

### 1.3 Microsoft GraphRAG

- 版本：**3.3.0**（2026-10-08），MIT；v3.0（2026-01-28）拆 monorepo 多套件。商業版為 Azure Foundry IQ 內建（GraphRAG Zero，2026-11，OSS 未收錄）。
- 管線：chunk（1200 tokens）→ 逐塊 LLM 抽 entity/relationship → 同名合併＋摘要 → Hierarchical Leiden 社群 → community reports → embedding。**索引成本約語料 12 倍 tokens**（每百萬語料 token 約 $2.71 GPT-4o mini ～ $159 GPT-4 Turbo）；graph extraction 佔約 75%。`graphrag update` 可增量但 community 只是附加、會漂移。
- 查詢：local（約 38.7k prompt tokens/題）、global（約 331k/題）、DRIFT（primer＋遞迴細化）、basic（向量）。延遲秒～數十秒。
- 部署：CLI＋`graphrag.api` library，**無官方 HTTP server**。
- 替代品：Graphiti（Apache-2.0，時間性 context graph，持續增量、sub-second，但需圖 DB＋Python 服務）、LlamaIndex PropertyGraphIndex、LightRAG、LazyGraphRAG（研究）。
- 來源：https://github.com/microsoft/graphrag/releases 、https://microsoft.github.io/graphrag/index/default_dataflow 、https://bardak.ai/posts/graphrag-cost

## 2. 本專案對照盤點（程式事實）

| 面 | 現況（證據） |
|---|---|
| AI 後端四路 | AFM 本機小模型（`YabomishInputController.swift`，macOS 26+）、CLI（`aiCommand` 預設 `/usr/bin/fm respond {prompt}`）、HTTP API（OpenAI Chat Completions 相容，keychain 存 key）、Hermes loopback（`CommaCommandRunner.swift:366-428`，只送 `send` 字串、60s 逾時） |
| preset 系統 | `commands.json type:"preset"` 樣板 `{clip}`/`{input}` 代換、可覆寫 endpoint/model/key/extra，經 `ai-endpoints.json` 命名端點補欄位（`CommaCommandRunner.swift:41-55,294-306`） |
| 解耦邊界 | `InputEngine` 純邏輯（無網路）→ `EngineDelegate` 協定（`engineDidRequestLLM`／`engineDidOpenLLMPrompt`／`engineDidOpenPresetPicker`）→ 控制器執行副作用。**InputEngine 永不直接碰網路** |
| 隱私紅線 | 密碼欄位永不聯想/記帳/快取；語境 64 字僅記憶體不落盤；Hermes 只送使用者明示的 `send` 字串 |
| 語料資產 | `bigram.bin`/`word_ngram.bin`/`word_news.bin`/`chengyu.bin`/`phrases.bin`＋`terms_*.bin`×28＋`english_10k.txt`；`corpus_manifest.json`＋SHA-256 下載驗證。**頻率統計表，非敘事文件** |
| Python 工具鏈 | 26 支建置腳本；含 `wiki_kg_pipeline.py`（NER→共現邊→nodes/edges/graphml，建置期產出、Swift 端無引用）、`poc_char_embedding.py`（char embedding vs n-gram 對照 POC，已標 STALE） |
| 執行期知識圖 | 不存在（執行期只有 n-gram 頻率查表＋字表） |

## 3. 逐框架評估 [推論]

### 3.1 LangGraph — 概念可借鏡，Server 不引入

- **契合點**：`interrupt()` 的語意與候選窗天然對應（AI 建議→使用者在候選窗選擇→續跑）；preset 多步翻譯（剪貼簿→翻譯→改寫→送出）是現成的 graph 候選；AFM 逾時重試（高熵混串 ASCII 尾段重試）已是手刻的條件分支節點。
- **不契合點**：Agent Server 需 Postgres＋Redis＋ELv2 license key，與「單機輸入法」部署模型衝突；checkpointer 落盤與「語境不落盤」紅線直接牴觸；REST/SSE 串流對單發 POST（`/ask` 60s）是殺雞用牛刀。
- **建議落地（兩段）**：
  1. 短期：維持現有 Hermes 單發橋接不變。
  2. 若做「多步本機 agent」（如 preset 鏈：取剪貼簿→AFM 改寫→API 翻譯→候選窗確認），在 Swift 端手刻最小狀態機：`struct GraphState`＋per-key reducer（lastWrite/append）＋super-step 迴圈＋`enum StepResult { done, suspended }`，**純記憶體、不落盤**（約數百行）。需要跨行程續跑/審批紀錄時，再評估 Hermes 後端改 LangGraph standalone（loopback＋Postgres 單容器），並注意 ELv2 散布條款。

### 3.2 LangChain — 概念借鏡，依賴不引入

- **契合點**：middleware 的 `before_model`/`after_model` 對應本專案的隱私閘（密碼欄位攔截、語境截斷）與回應後處理（meta 過濾、繁簡轉換）；`ai-endpoints.json` 命名端點已是 provider 抽象的輕量版；`content_blocks` 對應 `extra` passthrough。
- **不契合點**：v1 是雲端 agent harness，生產案例皆企業 SaaS；依賴樹（pydantic 等）＋LangSmith 潛在遙測擴大攻擊面；產品本體純 Swift、無 Python runtime 是硬約束；單發請求用現有 `runAIHTTP` 已足夠，`create_agent` 的工具迴圈價值用不到。
- **建議**：不引入。僅在 Python 建置腳本層（若未來寫 LLM 輔助的語料處理工具）借鏡 middleware 分層寫法；bridge 協定（`{"text": ...}` POST）維持不變——Hermes 服務端用什麼框架是使用者的部署選擇，本專案只定義介面。

### 3.3 GraphRAG — 執行期不用，建置期既有管線可升級

- **不契合（決定性）**：語料是 n-gram 頻率表，不是敘事文件——抽實體只會得到字串碎片，Leiden 社群無語意；索引需約 12 倍語料 tokens 的 LLM 呼叫（中文 1MB ≈ 33 萬字 → 約 400 萬 tokens、數分鐘～數十分鐘/次全量重建），且查詢秒～數十秒，與每鍵毫秒級目標衝突；無官方 HTTP server。
- **可借鏡（建置期）**：既有 `wiki_kg_pipeline.py` 已是「NER 實體→段落共現邊→圖」的離線管線，正是 GraphRAG 的 graph extraction 的傳統方法等價物（FastGraphRAG 路線：spaCy/NLTK＋共現）。可升級方向：
  1. **社群分析**：對既有 nodes/edges 跑 Leiden/Louvain，產出主題群組 → 餵給 `terms_*.bin` 專業詞典的分類校核與新詞發現（建置期離線，零執行期成本）。
  2. **Global/local 查詢的建置期應用**：用 community reports 幫忙挑「新詞候選清單」（哪些實體群正在新聞語料中崛起），再以既有頻率門檻進 `word_news.bin`——圖譜只當建置期探勘工具，產物仍是 bin 頻率表。
  3. **embedding 幾何**：GraphRAG Zero 的零-LLM 建圖思路（embedding＋幾何社群）可與既有 `poc_char_embedding.py` 的實驗銜接：若 POC 證明向量排序優於 n-gram，再談執行期引入小型 embedding 模型；目前 POC 已標 STALE，需先復活驗證。
- **紅線**：圖譜與摘要永不進 `InputEngine`；不碰 `freq.db`、密碼欄位、64 字記憶體語境。

## 4. 建議路線圖

| 階段 | 內容 | 成本 | 觸發條件 |
|---|---|---|---|
| P0（不做） | LangGraph Server／LangChain／GraphRAG 執行期引入 | — | 現有 bridge 已覆蓋單發需求；部署模型不合 |
| P1（可選，建置期） | wiki KG 加 Leiden 社群分析 → 新詞發現清單 | Python 手機 ~1 天；零執行期成本 | 語料更新時順手做 |
| P1（可選，執行期） | Swift 最小狀態機（不落盤）支援多步 preset 鏈＋候選窗 interrupt | Swift ~300 行＋測試 | 要做多步 preset（如翻譯→改寫→送出）時 |
| P2（再評估） | char embedding POC 復活對照（vs bigram.bin 排序品質/延遲） | 實驗 1 天 | P1 完成後；結果說話 |

## 5. 風險與邊界

- **隱私**：任何 checkpoint/store 落盤都違反語境不落盤紅線；GraphRAG 索引期的 LLM 呼叫若含使用者資料即破功（本專案語料是公開語料，建置期在開發機跑，無此問題）。
- **授權**：langgraph 核心 MIT 可嵌入；`langgraph-api` ELv2 禁止在未授權下散布——若未來用 standalone server 對外發佈需另議。
- **供應鏈**：Python 框架引入＝多一條依賴與資安面；輸入法產品應維持「除 opt-in AI 外零依賴」。
- **證據強度**：版本/成本/授權為 2026-12 官方來源；本專案對應關係為程式盤點事實；P1/P2 為推論，未實作驗證。
