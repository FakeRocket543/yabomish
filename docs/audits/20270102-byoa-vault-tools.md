# 2027-01-02 BYOA 準備進度：#108 vault skill／#109 Docker 工具箱

## 範圍與狀態
本輪先落地可版本控管、可 lint 的 BYOA 資產；**#107 本地 MCP server 尚未實作**，因此 #108 的真實 MCP client 端到端流程、#109 的 Colima build／digest／實際渲染仍待補，兩 issue 保持 open。

## #108 `yabomish-vault` skill
- 新增：
  - `skills/yabomish-vault/SKILL.md`
  - `skills/yabomish-vault/README.md`
  - `tools/test_vault_skill.py`
- Frontmatter：`name: yabomish-vault`（與資料夾同名、小寫 hyphen）、description 含觸發詞 `,,vault`／`,,report`／`,,notion`、選取文字、深入報告、圖表、本地 MCP。
- 指令契約（agent 用繁中）：
  - 永遠先 `get_selection` → `get_context`，不猜測使用者選取內容。
  - 寫入前先 `search_vault`，不憑空編造 `[[Note]]` 連結。
  - 只寫 `00-inbox/` draft，frontmatter `status: draft`，不直接改正式 note；不碰 `.obsidian/`。
  - 圖表只用 `docker run --rm -v <vault>:/vault yabomish/tools python chart.py ...`，存 `attachments/`，用 `![[chart.png]]`；禁止 host Python fallback。
  - 只回摘要與檔案路徑給輸入法；MCP 不可連線時明說需 tunnel／本地 CLI，不猜測、不假裝成功。
  - 安裝三步驟：`npx skills add yabomish/vault`／`/install yabomish-vault` → 確認載入與 MCP 連線 → `git pull`／重新安裝更新；純文字不需重裝 App。
  - 文件明示未逐一驗證所有 agent／版本，不宣稱特定 agent 必可用。
- 本輪驗證：`python3 tools/test_vault_skill.py -v` → **16 tests OK**（含圖表命令必須帶完整 Docker 硬化參數的 lint）。
- 待補（#108 驗收）：以真實 MCP client 走 `get_selection → get_context → search_vault → 撰寫 → append_inbox → review`，需等 #107。

## #109 `yabomish/tools` Docker 工具箱
- 新增：
  - `docker/tools/Dockerfile`
  - `docker/tools/requirements.txt`
  - `docker/tools/chart.py`
  - `docker/tools/mermaid-puppeteer.json`
  - `docker/tools/README.md`
  - `tools/test_docker_tools.py`
- 內容：`node:22-bookworm-slim` 基底（`ARG BASE_IMAGE` 可覆寫；不填假 digest）、Python 3.11 venv + `matplotlib==3.11.2`、pandoc、mermaid-cli + Debian chromium + Noto CJK 字型；非 root `tools` UID/GID 10001、`WORKDIR /opt/tools`、`chart.py` 可 `python chart.py` 直接跑、無模型憑證／docker socket／home 掛載。
- `chart.py` 安全邊界：
  - 白名單 `bar|line|pie|scatter|histogram`，輸入 JSON (`--data`) 或 `/vault` 下 CSV (`--input`)，大小／點數／系列／欄位上限。
  - 輸出限 `/vault/attachments/` 的 `.png`／`.svg`，路徑解析拒絕 `..`、前綴混淆、NUL、symlink 逃逸、非一般檔；原子暫存後 replace。
  - 無 `eval`／`exec`／subprocess／shell；matplotlib lazy import，讓 CLI 驗證與 `--help` 不需 matplotlib。
  - 結構化錯誤：`invalid_output_path`、`invalid_input_path`、`invalid_arguments`、`invalid_option`、`invalid_data`、`matplotlib_unavailable`、`output_write_failed`。
- 執行硬化（README 明列）：`--rm`、`--read-only`、`--tmpfs /tmp`、`--cap-drop ALL`、`--security-opt no-new-privileges`、`--network none`、`--memory 512m --cpus 1 --pids-limit 128`、`--user "$(id -u):$(id -g)"`、只掛選定 vault，host `timeout 60s`；Docker 未啟動不自動啟動 Colima，回 `docker_unavailable`。
- 本輪驗證：`python3 tools/test_docker_tools.py -q` → **33 tests OK**（Dockerfile 靜態安全檢查、chart.py AST／路徑逃逸／symlink attachments root／CSV 大小與長欄位／pixel budget／JSON／CLI 錯誤測試、README contract）。
- Reviewer 修正（`ByoaAndDeepFuzzReviewer` 8 findings 全數處理）：
  - skill 圖表命令補上 `--read-only`／`--tmpfs`／`--cap-drop ALL`／`--security-opt no-new-privileges`／`--network none`／資源上限／`--user`／`timeout`，lint 驗證所有旗標。
  - Docker README 移除 host Python／matplotlib fallback 指引，測試拒絕該類文字。
  - `chart.py` 拒絕 symlink 的 attachments／vault root；CSV 以 `MAX_CSV_BYTES+1` bounded read，`csv.Error` 轉 `invalid_data`；新增 `MAX_PIXELS=16_000_000` 防止 512MB 容器 OOM。
  - Docker tests 允許合法 `@sha256:<64hex>` digest pin（仍拒絕畸形 digest／placeholder），README digest 測試同步調整。
  - Deep fuzz 隨機 TG/NR/PH 迴圈改填 bounded random keyCount，確保真的進入 reader；Swift tests 1507 passed。
- 待補（#109 驗收）：Docker daemon 目前不可用（`docker info` 失敗；Colima installed but not running），尚未實際 `docker build`／`docker run`、取得 digest、釘選 tag/digest、在 Colima 下產 PNG 到 attachments，以及驗證 pip/npm 版本實際可安裝。

## #80 同步補強：corpus deep reader fuzz
- `WikiCorpus.swift`：`readTgValues`／`readPhrases` 改 static（以明確 offset 參數傳入），原本 query 呼叫改用 static 版本，行為不變；新增 `fuzzTGReadersForTesting`／`fuzzPhraseReadersForTesting`。
- `Tests/test_properties.swift`：新增 deterministic TGMM／PHMM／NRMM payload 正向、negative limit clamp；隨機／截斷 buffer 也走深層 reader。
- `./yabomish.sh test`：**1507 passed, 0 failed**。
- #80 仍 open：macOS 14/15/26/27 矩陣、多字 live soak、實際 15MB corpus soak／RSS 上限、stable DMG／公證未完成。

## 整合文件
- `README.md`、`docs/usage.md` 新增 BYOA vault skill／Docker 工具箱安裝三步驟、觸發詞與執行範例，並明確標示 MCP／Docker 實測待補。
- `docs/audits/20270102-release-hardening-status.md` 更新 deep fuzz 與測試數 1507。

## 驗證命令
- `python3 tools/test_vault_skill.py -v` → 16 OK
- `python3 tools/test_docker_tools.py -q` → 32 OK
- `./yabomish.sh test` → 1507 passed, 0 failed
- `./yabomish.sh build full`／`build nano` → 待本輪最後重建確認
