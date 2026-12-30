# AFM 自動訂正（錯字／專有名詞）可行性研究

日期：2026-12-30
環境：macOS 27.3.1（Build 26C91）、`/usr/bin/fm`（系統 Apple Foundation Model，`--greedy`）、`NaturalLanguage` NLTagger。
範圍：只做研究與 probe，**未接入 runtime**；不影響現有 `,,AI`／AFM 行為。

## 結論

- **明顯錯字／英文大小寫訂正：可行，但只適合做成 opt-in 的「校對建議」，不適合靜默自動改寫。** 嚴格指令下可抓到 `己經→已經`、`確任→確認`、`從新→重新`、`没→沒`、`NVDIA→NVIDIA`、`iphone→iPhone`、`macos→macOS`、`chatgpt→ChatGPT`，單次短句約 0.4–1.0 秒（含 CLI 啟動）。
- **專有名詞正名：部分可行。** 英文品牌大小寫與常見拼字表現不錯；中文譯名不穩定（`比爾蓋茨` 未自動轉台灣常用譯名，寬鬆指令還多補「公司」）。不應把模型當成可靠的正名資料庫；需要自訂詞庫／術語表做 deterministic 校正。
- **macOS NLP NER 對中文仍不可用。** 本機 NLTagger probe 的繁體中文詞全部 `Other`（NER）、`OtherWord`（POS），與先前 audit 一致；不建議用 NER 驅動中文實體校正。
- **建議先不自動背景校對。** 若要做，先做 opt-in 預覽式校對（`,,FIX` 或設定開關＋候選窗 diff／可撤銷），並加驗證護欄；不要每打一句就背景送出。

## Probe 結果

### 1. 寬鬆指令（要求只修錯字，但模型仍做了風格改寫）

代表案例（15 例，5.70 秒總計，平均約 0.38 秒／例）：

| 輸入 | AFM 輸出 | 判定 |
|---|---|---|
| 這份報告己經完成了。 | 這份報告已經完成了。 | ✅ 正確 |
| 請你幫我確任一下時間。 | 請你確認一下時間。 | ✅ 正確 |
| 他從新整理了一遍資料。 | 他重新整理了一遍資料。 | ✅ 正確 |
| 這個功能還没測試。 | 這個功能還沒測試。 | ✅ 正確（含異體字） |
| 我用 NVDIA 的顯卡跑 Llama 模型。 | 我用 NVIDIA 的顯卡跑 Llama 模型。 | ✅ 正確 |
| 蘋果的 iphone 和 macos 都很受歡迎。 | 蘋果的 iPhone 和 macOS 都很受歡迎。 | ✅ 正確 |
| OpenAI 在 2022 年推出 chatgpt。 | OpenAI 在 2022 年推出 ChatGPT。 | ✅ 正確 |
| 我們的會議在明天辨公室舉行。 | 我們的會議在明天辨公室舉行。 | ❌ 漏抓 |
| 請你幫我確認一下時間，謝謝。 | 請您確認一下時間，謝謝。 | ⚠️ 誤改人稱（你→您） |
| 臺灣的颱風季節通常在夏天。 | 臺灣的颱風季節通常在夏季。 | ⚠️ 誤改同義詞 |
| 這個 API response 有點慢，請工程師檢查。 | 這個 API 回應有點慢，請工程師檢查。 | ⚠️ 過度翻譯 |
| 請寄信到 test@example.com，主旨寫 IMPORTANT。 | 請寄信至 test@example.com，主旨寫 IMPORTANT。 | ⚠️ 誤改到→至 |
| 比爾蓋茨創辦了微軟。 | 比爾蓋茨創辦了微軟公司。 | ⚠️ 未正名且新增詞 |
| 請不要改寫這句話：這是一個測式。 | 這是一個測驗。 | ❌ 丟掉前半句 |

### 2. 嚴格指令（只允許明確錯別字與英文品牌大小寫，禁止改人稱／同義詞／新增詞）

9 例，3.56 秒總計（約 0.40 秒／例）：

| 輸入 | AFM 輸出 | 判定 |
|---|---|---|
| 這份報告己經完成了。 | 這份報告已經完成了。 | ✅ |
| 請你幫我確認一下時間，謝謝。 | 請你幫我確認一下時間，謝謝。 | ✅ 原樣 |
| 臺灣的颱風季節通常在夏天。 | 臺灣的颱風季節通常在夏天。 | ✅ 原樣 |
| 這個 API response 有點慢，請工程師檢查。 | 這個 API response 有點慢，請工程師檢查。 | ✅ 原樣 |
| 請寄信到 test@example.com，主旨寫 IMPORTANT。 | 請寄信到 test@example.com，主旨寫 IMPORTANT。 | ✅ 原樣（URL／email 未被破壞） |
| 我用 NVDIA 的顯卡跑 Llama 模型。 | 我用 NVIDIA 的顯卡跑 Llama 模型。 | ✅ |
| 蘋果的 iphone 和 macos 都很受歡迎。 | 蘋果的 iPhone 和 macOS 都很受歡迎。 | ✅ |
| 比爾蓋茨創辦了微軟。 | 比爾蓋茨創辦了微軟。 | ✅ 不改（但也未正名） |
| 請不要改寫這句話：這是一個測式。 | 這是一個測驗。 | ❌ 仍丟掉前半句 |

嚴格指令能大幅降低誤改，證實**可透過 prompt 收斂風格漂移**；但模型仍無「不得改動任何其他字」的硬保證。特別是輸入含指令語氣時，模型可能把整句當成待改寫對象並丟失片段。

### 3. NLTagger（NaturalLanguage）

probe 文字：

> 蘋果公司的執行長庫克在加州發表 iPhone，並提到台積電與 NVIDIA 的合作。

輸出：所有詞（蘋果、庫克、加州、iPhone、台積、電、NVIDIA…）的 `nameType` 都是 `Other`；`lexicalClass` 幾乎全 `OtherWord`。英文 `test@example.com`／`IMPORTANT` 也全是 `Other`。結論：**不能靠 NER 找中文錯字或專名**；AFM 的優勢是上下文生成，不是實體標註。

## 可能的產品設計（若要做）

1. **觸發方式**：明確 opt-in／手動觸發（例如 `,,FIX` 指令、候選窗「校對」按鈕或設定開關的停頓建議）；不要每個 commit 自動替換。
2. **套用方式**：先顯示 diff／候選，不直接改使用者已送出的文字；接受後才替換，Escape 取消；重用 `AFMCompletionCoordinator` 的 activeSession／Secure Event Input／generation／cancel 護欄。
3. **輸出驗證**（必須有，不能只靠 prompt）：
   - 只接受單行、無說明文字、長度相近、編輯距離低的結果；保留 URL、email、程式碼、數字與標點。
   - 若原句含中文時，限制只改動少數鄰近字元；拒絕整句重寫（可抓出「請不要改寫...→這是一個測驗。」這類丟句）。
   - 拒絕把 `你→您`、`夏天→夏季`、`response→回應`、`到→至` 等風格改寫纳入預設；以少量 few-shot 或 allow-list 規則校準。
4. **專有名詞**：英文品牌大小寫可由 AFM 當第一層，但 canonical 中文譯名／人名／公司名應使用可維護的術語表（使用者自訂詞庫／內建 glossary）；AFM 只做候選，不直接覆寫。
5. **模型與資源**：沿用 macOS 26+ `SystemLanguageModel`、短 `maximumResponseTokens`、`generationOptions(.greedy)`；每句約 0.4–1 秒（本機短句 probe），要 debounce、可取消；模型不可用時完全無感 fallback。
6. **驗證資料**：正式接入前需 100–300 句真實語料（含正確句子、錯字、專名、中英混打、URL／email、同義詞陷阱）測 precision／recall／誤改率；目前 probe 只足以判斷「有潛力，但不可無條件自動」。

## POC 實作（2026-12-30）

已依上述建議落地最小 PoC（issue #68，stable/dev；`-DMINIMAL` 編譯期剔除）：

- 觸發：`,,FIX` + Space。入口在 `CommaCommandDispatcher`，經 `InputEngineDelegate.engineDidRequestProofread()` 交給 `AFMProofreadCoordinator`。
- 模型：本機 `SystemLanguageModel.default`（macOS 26+、greedy、最多 96 tokens），只傳目前 AFM 語境（上限 64 字）。
- 預覽：候選窗顯示「1 = 校正文字／2 = 取消（保留原文）」＋ diff 摘要 toast；按 `1` 或滑鼠點擊才替換、`Esc` 取消。替換前以 `attributedSubstring(from:)` 驗證游標前原文仍相同，失敗則保留原文。
- 護欄（`AFMProofread.validate`）：單行、拒收說明前綴、保留 URL／email／反引號程式碼／數字；長度差異 ≤ 1、Character Levenshtein 距離 ≤ max(3, min(8, 字數/5))；擋掉人稱（你→您）、同義詞（夏天→夏季）、過度正式（到→至）、翻譯（response→回應）等風格改寫；沿用 activeSession、Secure Input、generation 與組字中不顯示。
- 驗證：`AFMProofread` 單元測試 12 項＋`,,FIX` 派送 5 項；實際 Foundation Model harness 11/11：10 句 probe 中 4 句被安全校正（`己經→已經`、`NVDIA→NVIDIA`、`iphone/macos` 大小寫、`辨公室→辦公室`），其餘 6 句維持原樣或被護欄拒收，沒有風格／同義詞誤改；`,,FIX` 命令、候選窗取消／接受、原文比對與 context 更新全部通過。`./yabomish.sh test` 859 passed, 0 failed。仍維持 opt-in、不背景自動改寫；中文專名正名與更大規模 precision／recall 評估留在 issue #68。

## 建議

- **短期不自動接入**；先以 `,,FIX` 或設定頁 opt-in 的「校對建議」模式做小型 POC（只修明顯錯字＋英文品牌大小寫，必經預覽與驗證）。
- **中文專名先建詞庫**；不要把 NLTagger／AFM 當唯一正名來源。
- 這份研究可作為後續 issue 的基準；若要做，應另開 POC 與驗證清單（不以目前零星 probe 直接上正式版）。
