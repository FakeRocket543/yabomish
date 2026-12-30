# oMLX 相容性實測與 CAI 自測可行性

日期：2026-12-30

## 1. oMLX 實測

### 環境與啟動方式

- oMLX `0.8.9`，由 Homebrew cask 安裝：`brew install --cask omlx`
- 實測啟動（headless）：
  `omlx serve --model-dir ~/.omlx/models --host 127.0.0.1 --port 8000 --headless`
- 測試模型：`qwen2.5-0.5b`（另測 `qwen3.5-4b` 觀察 reasoning 行為）
- **API key 設定**：第一次啟動時 oMLX 會寫入 `~/.omlx/settings.json`；本次重啟後 `auth.api_key` 已設定、`allow_unauthenticated_inference=false`，所以後續 `/v1/*` 要求 Bearer key。oMLX 0.8.9 全新 loopback 設定不一定強制驗證；文件以「若啟用 API key 驗證」描述，不宣稱所有安裝預設都要求。

### 實測結果

| 項目 | 結果 |
|---|---|
| `GET /v1/models` 無 key（本機伺服器已啟用驗證） | HTTP 401 `{"error":{"message":"API key required",...}}` |
| `GET /v1/models` 帶 key | HTTP 200，列出 16 個模型 |
| `POST /v1/chat/completions`（`qwen2.5-0.5b`，帶 model） | HTTP 200、`finish_reason=stop`、`choices[0].message.content` 為非空字串 |
| `POST /v1/chat/completions` 省略 `model` | HTTP 422 `body -> model: Field required` |
| `POST /v1/chat/completions` 帶 `"model": ""` | HTTP 404 `Model '' not found` |
| Yabomish `LLMCommandCoordinator`（實際 HTTP 路徑，帶 key） | 成功，0.21 秒；結果進剪貼簿並顯示提示 |
| 同上但未帶 API key | 失敗並提示 `LLM 失敗：HTTP 401：...`（0.10 秒） |
| `AITab.probe`（實際設定精靈探測） | `:8000` → `requiresAuth=true`、副標「需要 API key；請確認服務身分」；`:11434`／`:1234` 未偵測到 |
| 設定精靈 UI | review 前的版本已以截圖確認 AI 分頁可顯示偵測到的本機選項；review 後最終標題（「本機服務 :8000（可能是 oMLX）」與「請確認服務身分」提示）由 probe harness 與 full build 驗證 |

### 額外觀察

- `qwen3.5-4b` 在這台機器上會進入 reasoning：1200 token 內只回 `reasoning_content`（`content` 為 null），不帶 token 上限直接請求 90 秒仍逾時；不適合目前 60 秒逾時的輸入法路徑。一般指令模型（如 `qwen2.5-0.5b`）正常。
- 小模型回覆品質有限（例如英文回覆或簡體字），這是模型能力，不是 HTTP 相容性問題。
- oMLX API 回應形狀與 OpenAI Chat Completions 相容；目前 Yabomish 只實作 non-streaming `choices[0].message.content`。

### 本次程式調整

- 設定精靈新增 oMLX `:8000` 探測；`401/403` 時不直接斷定是 oMLX：`:8000` 以中性標題「本機服務 :8000（可能是 oMLX）」呈現，副標提醒確認服務身分；只有 `/v1/models` 回 200 且模型 `owned_by == "omlx"` 時才命名為 oMLX。
- 本機服務設定步驟新增 API key 欄位；模型清單未回傳時顯示必填模型名稱欄位，不允許空白模型（oMLX 會回 422）。重新執行精靈且目標相同時保留既有模型與 key；切換目標時不沿用舊目標的 key。
- 套用本機目標時以本次緩衝值覆寫全域 key（可為空），避免把雲端金鑰送到 localhost；從本機切到雲端時不預填本機 key，變更服務商時清空 key，避免金鑰跨服務商外洩。
- oMLX 不列入一鍵指令的 `local:N` 選單（preset 只能帶 baseURL，無法安全帶入 key／模型）；請建立「已存端點」並以「端點：〈名稱〉」參照。`resolveAITarget` 仍辨識 `127.0.0.1:8000` ↔ `local:8000`，供既有手動設定 round-trip 使用。
- 手動設定說明、`docs/usage.md`、網站手冊同步補上 oMLX 埠、API key、必填模型與已存端點限制。

## 2. CAI 分數能否自測

### 結論

- **官方 53.6 分無法只靠本機原始碼重算。**
  - 公開的 `cai` CLI 是 reference scorer，只接收生產者提供的證據包（evidence bundle）並折算出分數；不負責跑偵測器。
  - 官方調查的 evidence bundle／signed delivery 目前沒有公開下載：CCA bundle API 需要 organisations API key（無認證回 401），公開的只有 HTML 報告與 redacted SARIF。
  - Canine Code Analyzer 的偵測器（Swift/Python parser、duplicate/secret scanner、Semgrep/gitleaks 設定）不是開源；`cca.canine.dev` 也尚未提供公開 CLI。
- **可以自測「部分項目」**：CAI 的 rubric、40 個計分維度定義與公式公開，足以做可重現的 baseline 與自我檢查，但結果只能稱為 self-estimate，不是官方分數。

### 已驗證

- 下載並驗證 `cai` v1.0.0 osx-arm64：
  SHA-256 `e1e8ddbafa52e5390b518b6f2c7cddfa2854f84e7bcfa814cdb5d023ab723cae` 相符；`./cai --version` 回 `cai 1.0.0`，內含 `rubrics/`。
- 若日後取得官方 evidence.json，可直接本機重算：
  `cai score evidence.json --rubrics ./rubrics`
  `cai verify evidence.json --rubrics ./rubrics --expect 53.6`

### 目前可自動檢查的 baseline（不需 proprietary engine）

| 類別 | 指令／檢查 | 目前觀察 |
|---|---|---|
| 測試／建置 | `./yabomish.sh test`、`./yabomish.sh build full`、`./yabomish.sh build nano`、`cd site && npm run build` | 本次通過 |
| License 風險 | 解析 `site/package-lock.json` 的 `@img/sharp-*` | 19 個 `@img/sharp-*` 套件中，11 個含 `LGPL-3.0-or-later`（8 個 libvips 平台包 + 3 個 wasm/win32 包） |
| npm 過期／漏洞 | `cd site && npm outdated --omit=dev`、`npm audit --omit=dev` | 可重現 D12/D14 線索 |
| Secret 掃描 | `gitleaks dir .`／`gitleaks git .` | 需安裝 gitleaks；目前沒有 CI gate |
| SAST | Semgrep（security-audit／owasp-top-ten）、CodeQL Swift | 目前沒有 CI gate；無 `os.Logger` 結構化診斷 |
| 文件／流程 | README 字數與標題、`rg -n 'uses:|os\.Logger' .github`、ADR 目錄、Release workflow | `.github/workflows` 目前僅 `deploy-docs.yml`；Forgejo 另有 `test.yml` |

### 建議自測流程（不冒充官方分數）

1. 固定 commit，跑測試與建置。
2. 以 `license-checker`、`npm outdated`、`npm audit`、`osv-scanner`、`gitleaks`、`semgrep` 產生本機證據。
3. 對照 CAI 公開的維度公式建立 self-estimate（或將人工整理的 evidence JSON 交給 `cai score`）。
4. 若要提升官方分數，優先處理報告指出的四項：移除／替換 11 個 LGPL 套件、加入 `os.Logger` 可觀測性、在 CI 加入 SAST／secret scan／Dependabot、補 ADR 與 release automation。

> 注意：目前官方調查固定在同一個 commit（`19cc2d3`），後續程式重構與功能變更不會自動反映在分數上，需等 Canine 重新掃描。
