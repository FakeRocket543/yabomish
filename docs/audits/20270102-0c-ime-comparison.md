# 2027-01-02 評估：`0c-biggo/0c-ime`（靈犀注音 0C）與 Yabomish 的做法路徑比較

> 依指定，此評估**不使用 `gh` CLI／gh 工具**；來源為 GitHub 公開網頁內容（READ 抓取）、官網文件與搜尋結果。網址列於文末。

## 1. 對方是什麼（觀察事實）
- **定位**：免選字的開源**注音**輸入法，主打「整句注音打下去由前文選字」；支援 Linux（Fcitx5／IBus）、macOS（InputMethodKit）與 Windows（TSF），另有注音、拼音、小鶴雙拼與字根版。Repo 語言 Go，授權 **AGPL-3.0**；公開 D512 模型為 **MIT**。
- **引擎架構**：桌面核心 `0c-server` 是 **C17** 程式，經 IPC 與各平台外殼溝通；外殼分別是 Swift macOS IMK、Rust Windows TSF、C++ Fcitx5、Go IBus；設定程式 Tauri；更新／下載由 Go `0c-update` 處理。
- **選字流程**：
  1. 依注音在詞庫建立詞圖，用 unigram／bigram 統計模型 + Viterbi 取 N-best（前 8 名）。
  2. 自訓 **D512 因果 Transformer decoder**（8 層、寬度 512、8 heads、約 3,261 萬參數，非通用 LLM 權重；RoPE、GeGLU）以「前文最多 64 字＋注音＋候選」重排前 8 名。
  3. 個人詞庫學習；信心足夠才顯示 Tab 補全（只來自詞庫／個人片語，不生成新內容）。
  4. 另有雙向 Transformer encoder 的「送出時補標點（Beta）」。
  5. 推論用自製 C 程式 `0c-neural` 在 CPU 執行；模型合計約 250 MB；>100ms 或模型不可用時退回統計排序，不卡打字。
- **評測**：事前凍結的台灣新聞 6,000 例（一半困難同音短詞），只評一次；傳統 NLP 首選正確率 76.9%，Transformer 重排 86.0%／86.1%（首選錯誤約少四成）。另公布不打聲調、補標點 precision/recall 等數據與限制（非真人打字紀錄、罕見人名仍可能手選）。
- **隱私**：全本機 CPU 推論、不上傳；密碼／PIN／私人欄位、暫停學習、英數模式不送文字給模型；log 只記次數／耗時。
- **MCP／本機 API**：`0c-mcp` 是**把只支援 stdio 的 MCP client 轉接到本機 HTTP API** 的橋接程式，目的主要是「讓 AI 助手幫忙加詞／管理我的詞彙」。API 只接受本機連線、預設關閉、需在設定頁開啟；token 每次從 token 檔讀取（MCP 設定不需放 token）；關閉後轉送回報失敗。
- **維護／發布**：`make assets` 從 release 取字典與配對模型（含 SHA256）；多平台建置與自動更新；release 提供 source/model tarball 與 SHA256SUMS。

## 2. Yabomish 目前做法（對照）
- **定位**：macOS 14+ 的純 Swift／零依賴 InputMethodKit 輸入法；以嘸蝦米 `.cin` 為主，支援多字表（倉頡、行列30、大易）與多種碼表操作（VRSF、`,` 指令、快捷碼、snippets、候選排序、pin、詞快拼、模糊比對、繁簡／反查／翻譯／OCR）。
- **引擎**：Swift `InputEngine` + `CandidatePipeline`（#84 明示 Tier 1–6：user shortcut > builtin/plugin snippet > cross-provider pin > exact CIN > word quick > fuzzy）；同步 Swift 單體＋Shared 程式碼；macOS InputMethodKit 外殼；SwiftUI Prefs。
- **AI／本機模型**：沒有自有大型神經網路；提供本機 deterministic 校訂提示（#91）、Apple Foundation Models（AFM，macOS 26+）、ACP／BYOA 外部 agent 與自訂端點；隱私預設本機、明確送出 endpoint 才離機。
- **個人化**：字頻學習、上下文、pin、詞快拼；#83 新增本機文件產生的 `word_quick_personal.tsv` 同碼重排與 hold-out 評估（不產生新詞、不上傳）。
- **MCP／agent 整合**：比對方更廣的 **五工具本機 HTTP MCP**（`get_selection`、`get_context`、`search_vault`、`append_inbox`、`create_chart`），直接由 App sidecar 啟動（127.0.0.1、parent-pid watchdog、vault-less 選取/context 模式、screen lock/disable 停用）；`yabomish-vault` skill 把選取文字→Obsidian draft→圖表；Docker `yabomish/tools` 隔離圖表生成。ACP 與 MCP 分離，不 spawn agent、不管理 API key。
- **評測**：目前以 deterministic 規則測試與小型 fixed eval（15 案例校訂）為主；尚無像 0c-ime 的大規模凍結語音／注音語句 benchmark 或自訓模型。
- **發布**：MIT license；macOS 原生 bundled/Dev/nano 變體，release 公證／DMG／版本凍結仍在 #80 補強。

## 3. 相同方向（相接近的路徑）
1. **本機優先與隱私**：兩者都把推論／選字保持在本機，雲端只在使用者明確設定時才發生；敏感欄位／安全輸入不碰 AI。
2. **統計／規則先、模型後，且模型失敗要 fallback**：0c-ime 是 Viterbi→Transformer 重排 + 逾時退回統計；Yabomish 是 deterministic 規則／字表／詞庫 + AFM／外部模型，失敗不卡打字。
3. **本機 API 預設關閉、僅 localhost、tunnel 需明確同意**：0c-mcp 的 API 預設關閉＋token 檔；Yabomish MCP 綁 127.0.0.1、tunnel 預設關閉、token/env/file 驗證。
4. **個人化在本機**：0c-ime 個人詞庫與補全；Yabomish 字頻、pin、個人詞快拼表與 hold-out。
5. **評測驅動**：0c-ime 明確凍結測試規格與只評一次；Yabomish #91/#83 也開始用 fixed corpus＋hold-out 指標，但規模仍小。
6. **平台殼與選字邏輯分離的趨勢**：0c-ime 用 C 引擎 IPC；Yabomish 也把 InputEngine 拆成 Shared／HostAdapters／CandidatePipeline（#84/#104），方向相近但尚未正式 IPC。

## 4. 不同路徑（核心差異）
| 面向 | 0c-ime | Yabomish |
|---|---|---|
| 輸入核心 | 注音／拼音／雙拼的「整句統計解碼＋神經重排」 | 多字表 CIN（嘸蝦米／倉頡／行列／大易）＋碼表操作與詞快拼 |
| 候選決策 | 大詞庫詞圖 Viterbi + 自訓 Transformer 重排前 8 名 | 明示 Tier 規則（捷徑、snippet、跨 provider pin、CIN、詞快拼、fuzzy） |
| 模型 | 自訓 32.6M D512、C 推論、雙模型約 250MB；另有補標點模型 | 無自訓模型；使用 Apple Foundation Models／外部端點／ACP；校訂為 deterministic |
| 平台 | Linux／macOS／Windows（多語言外殼＋Tauri Prefs＋Go 更新器） | macOS 14+（Swift IMK＋SwiftUI Prefs＋Dev/nano 變體） |
| MCP 目的 | stdio→localhost 橋接，讓 AI 助手加詞／管理詞彙 | App 內嵌 localhost HTTP MCP：選取／context／Obsidian vault draft／Docker charts／skill |
| 授權 | 主程式 AGPL-3.0、公開模型 MIT、字典／語料另列 | MIT License |
| 發布 | 多平台安裝包、自動更新、模型／字典 tarball＋SHA | macOS 安裝、#80 release hardening 進行中 |

## 5. 誰的做法更好／風險
- **0c-ime 強項**：垂直整合的統計＋神經選字品質與可信評測；跨平台核心／外殼分離；發布與模型資產治理完整；注重延遲上限與 fallback；對「注音同音字」這類高歧義問題是針對性解法。
- **0c-ime 代價／風險**：模型 250 MB 與常駐 CPU／記憶體成本；需自訓資料與校準；對非注音（如嘸蝦米／倉頡／行列／大易）與 BYOA 工作流不直接適用；模型只覆蓋其詞庫／領域，訓練資料與授權需治理；AGPL 對衍生整合有授權約束。
- **Yabomish 強項**：多字表、快捷碼／snippets／pin／詞快拼的產品深度；macOS 原生零依賴小體積；MCP／vault／Docker 工具箱的 BYOA 整合範圍比 0c-mcp 廣，且與 ACP 分離；MIT 授權寬鬆。
- **Yabomish 風險／差距**：缺乏自有模型與大規模凍結評測；候選／排名邏輯過去散落（#84 已收斂但要持續驗證）；跨平台瓶頸在 Swift/IMK 單體；發布 hardening（DMG／公證／更新）尚未完整；MCP 真實第三方 client／AX 權限與 Prefs UI 實機驗收仍待補。

## 6. 建議 Yabomish 的路徑（不必照抄，借鏡互補）
1. **用 #84 CandidatePipeline 當未來神經重排的插槽**：先保持 Tier 規則；若要提升注音／詞候選正確率，可選擇性加入本機 reranker（可研究 0c 公開 MIT D512 模型或接 AFM），以「前 k 名候選＋前文」重排，設嚴格延遲預算與統計／規則 fallback；不把 250 MB 模型當預設綑綁。
2. **把評測制度化**：擴大 #91/#83 的 fixed corpus 成依輸入法／模式分層的凍結 benchmark（首選正確率、修正率、延遲 p95/p99、誤報／漏報），事前凍結只評一次；避免只有小案例與合成 fixture。
3. **保留產品差異化**：多字表＋BYOA（selection→vault→charts）＋MATCH 透明規則與 pin 是對方沒有或較弱的區域；不要為了追逐模型而犧牲零依賴、快速啟動與離線可用。
4. **可借鏡 0c-mcp 的 stdio bridge 與 token 檔設計**：若某些 MCP client 只支援 stdio，提供薄橋接器；token 每次讀取檔、避免寫進 MCP 設定；Yabomish 已有 token-file/env，可再補 stdio 前端與「加詞至個人詞庫」API（目前 MCP 五工具刻意不含詞庫管理，若要做需另開權限與審核）。
5. **架構演進**：若未來擴 Windows／Linux，先正式化 Shared 引擎邊界／IPC（#84 的 CandidateItem 已是好開始），不要直接搬 Swift IMK 單體；可研究 0c-ime 的核心／外殼分離，但避免過早多語言重寫。
6. **發布治理**：參考其 release checksum／模型 manifest／配對版本策略，把 Yabomish #80 的 stable DMG、公證、版本凍結與更新器補齊；若引入任何外部模型／字典，比照 0c-ime 明確分開授權與 SHA 釘選。

## 7. 結論
- **方向相近**：都是本機優先的輸入法＋近年加入本機 AI／MCP 生態，重視 fallback、隱私與評測。
- **路徑不同**：0c-ime 是「注音專用、跨平台、自訓 Transformer 整句選字」的深模型產品；Yabomish 是「macOS 多字表＋規則透明候選 pipeline＋BYOA vault/agent 工具」的廣整合產品。
- 兩者不是替代關係；Yabomish 最合理策略是**保留規則透明與 BYOA 差異化，借用其凍結評測、可選神經重排插槽、stdio 橋接與發布治理**，而不是轉向 AGPL 的注音單體架構。

## 來源（未使用 gh CLI）
- GitHub repo 網頁／README：<https://github.com/0c-biggo/0c-ime>
- 技術頁（Transformer／評測／模型／補標點）：<https://0c.biggo.com/technology/>
- 0c-mcp 文件（stdio→localhost API、token 檔、預設關閉）：<https://0c.biggo.com/docs/cli/0c-mcp/>
- Releases（版本／tar.xz／SHA256SUMS 由搜尋結果摘要佐證）：<https://github.com/0c-biggo/0c-ime/releases>
- Yabomish 本地報告：`docs/audits/20270102-unified-candidate-pipeline.md`、`docs/audits/20270102-mcp-app-integration.md`、`docs/audits/20270102-byoa-vault-tools.md`、`docs/audits/20270102-personal-word-quick-mvp.md`、`docs/audits/20270102-local-mcp-and-proofreading-eval.md`
