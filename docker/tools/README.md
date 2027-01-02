# yabomish/tools（離線工具箱）

給 `yabomish-vault` skill 使用的容器工具箱（issue #109）：在沒有網路、非 root、唯讀根檔案系統的條件下，把圖表、文件轉換與 mermaid 圖寫入 vault 的 `attachments/`。

- 映像名稱：`yabomish/tools`
- 工作目錄：`/opt/tools`（`chart.py` 位於此，故 `python chart.py` 可直接執行）；vault 僅掛載於 `/vault`
- 執行身分：內建非 root 使用者 `tools`（UID/GID `10001`）；執行時建議以 `--user "$(id -u):$(id -g)"` 對齊 host 檔案擁有者
- 映像內不含任何 agent／模型憑證（沒有 API key、token、ssh key、docker socket 或 home 目錄）

## 內容

| 檔案 | 用途 |
|---|---|
| `Dockerfile` | 建構 `yabomish/tools`：Python 3.11 + matplotlib、pandoc、mermaid-cli（Node 22 + Debian chromium）、Noto CJK 字型 |
| `chart.py` | 安全圖表 CLI：白名單圖表類型與選項，輸出限定在 `/vault/attachments/`，不執行 shell／eval |
| `requirements.txt` | Python 直接依賴（`matplotlib==3.11.2`） |
| `mermaid-puppeteer.json` | mermaid-cli 在容器內使用的 chromium 設定（見下方沙箱說明） |

## 版本與釘選

- 基礎映像：`node:22-bookworm-slim@sha256:c88745c2d38bc82ba20d2bdfdb18423b1d2b8968dbcfc6dbae140044ed14b31e`（Dockerfile 已釘選；`ARG BASE_IMAGE` 可覆寫；Debian bookworm 提供 Python 3.11、pandoc、chromium）
- 2027-01-02 實測：Docker 29.5.2／Colima 0.10.3；`docker build -t yabomish/tools docker/tools` 成功；本地映像 ID `sha256:997589f6de7cd567227fd53cab7240dd36ee936ffff7ccb23eec8fb300958b60`（約 650 MB，未推送 registry）；硬化參數下 `chart.py` 產生 PNG 成功（1185×660、11,729 bytes）。
- Python：`matplotlib==3.11.2`（要求 Python >= 3.11）
- mermaid：`@mermaid-js/mermaid-cli@12.2.0` + `puppeteer@25.9.0`（mermaid-cli 12 要求 Node >= 22.13、puppeteer ^25）
- 系統套件：Debian apt 的 `pandoc`、`chromium`、`fonts-noto-cjk`、`fonts-dejavu-core`（未另釘 apt 版本）

上述版本號已於 2027-01-02 經實際 Docker build 驗證可安裝；基礎映像 digest 已釘選於 Dockerfile。`yabomish/tools` 為本機建置映像（無 registry RepoDigest），本地映像 ID 記錄如上；若發佈到 registry 再補 `tag@sha256`。需要更新釘選時：

```shell
# 1. 先 build，取得實際基礎映像與成品 digest
docker build --pull -t yabomish/tools:local docker/tools
docker image inspect --format '{{index .RepoDigests 0}}' node:22-bookworm-slim
docker image inspect --format '{{index .RepoDigests 0}}' yabomish/tools:local

# 2. 把基礎映像改成 node:22-bookworm-slim@sha256:<實際 digest>（覆寫 Dockerfile 的 ARG BASE_IMAGE）
#    重新 build 後以版本 tag 標記成品，例如 yabomish/tools:0.1.0
docker build --pull \
  --build-arg BASE_IMAGE='node:22-bookworm-slim@sha256:<實際 digest>' \
  -t yabomish/tools:0.1.0 docker/tools
docker image inspect --format '{{index .RepoDigests 0}}' yabomish/tools:0.1.0
```

請把實際取得的 digest 記錄在發佈文件或映像標籤；本目錄不預填猜測值。若需要完整 Python 間接依賴鎖定，build 後可執行：

```shell
docker run --rm --entrypoint /opt/venv/bin/pip yabomish/tools:local freeze
```

## 建構

```shell
docker build -t yabomish/tools:local docker/tools
```

首次建構需要網路下載 apt／npm／pip 套件；以 `--network none` 執行時不需要網路。建構不會下載 puppeteer 自帶的瀏覽器（`PUPPETEER_SKIP_DOWNLOAD=true`），改用 Debian 的 `/usr/bin/chromium`。

## 執行：安全旗標

所有執行範例都使用以下硬化參數，請勿任意省略：

| 旗標 | 作用 |
|---|---|
| `--rm` | 容器結束即刪除，不殘留可寫層 |
| `--read-only` | 根檔案系統唯讀；僅 `/tmp` tmpfs 與掛載的 vault 可寫 |
| `--tmpfs /tmp:rw,nosuid,nodev,size=256m` | 提供 matplotlib 快取、mermaid/puppeteer 暫存；不落盤 |
| `--cap-drop ALL` | 移除所有 Linux capability |
| `--security-opt no-new-privileges` | 禁止提權（setuid 等） |
| `--network none` | 執行期完全斷網 |
| `--memory 512m --cpus 1 --pids-limit 128` | 限制記憶體、CPU、行程數 |
| `--user "$(id -u):$(id -g)"` | 以非 root 且與 vault 擁有者相同的 UID/GID 執行 |
| `-v "$VAULT":/vault:rw` | **只掛載使用者選定的 vault**，不掛 docker socket、不掛 `$HOME`、不掛其他目錄 |
| `timeout 60s`（host 端） | 限制單次執行時間；容器本身沒有內建逾時 |

另外：

- 不得在容器內外自動啟動 Docker／Colima daemon（例如 `colima start`）；Docker 不存在或未啟動時，呼叫端（`yabomish-vault` skill／`create_chart`）應回傳結構化的 `docker_unavailable` 警示，而不是嘗試啟動守護程序。
- 映像不以 `--privileged` 執行，也不使用 docker socket。
- `mermaid-puppeteer.json` 在容器內 Chromium 加上 `--no-sandbox`：容器本身已由 `--cap-drop ALL`、`--security-opt no-new-privileges`、`--network none` 與唯讀根目錄隔離，非 root 加上移除 capability 後 Chromium 內層沙箱通常無法啟動，因此關閉內層 sandbox；僅在這些容器旗標齊備時使用。

## 圖表：`chart.py`

`chart.py` 只接受白名單圖表類型與 JSON／CSV 資料，不執行任意 Python／shell／eval；輸出必須解析到 `/vault/attachments/` 之下（巢狀子目錄允許，但拒絕 `..`、同名前綴目錄、symlink 逃脫與非 `.png`／`.svg` 副檔名）；`--input` CSV 也只讀 `/vault/` 之下的 `.csv`。資料上限：1 MiB JSON／CSV、12 個系列、5,000 個點／值、100 個標籤。

`--type` 可省略，預設為 `bar`。支援的 `--type`：

- `bar`、`line`：`{"labels": [...], "values": [...]}` 或 `{"labels": [...], "series": [{"name": "...", "values": [...]}]}`
- `pie`：`{"labels": [...], "values": [...]}`（非負、總和 > 0）
- `scatter`：`{"points": [[x, y], ...]}` 或 `{"series": [{"name": "...", "points": [[x, y], ...]}]}`
- `histogram`：`{"values": [...]}`，可選 `"bins": 1..100`

輸入二選一（互斥）：

- `--data '<JSON>'`：上方 JSON 格式；`--data -` 從 stdin 讀 JSON。
- `--input /vault/.../data.csv`：UTF-8 CSV，須位於 `/vault/` 之下（拒絕 symlink 逃脫；上限 1 MiB）。第一列為表頭：第一欄是標籤欄，其餘為數值欄（1..12 欄）；後續每列第一欄是標籤（最多 100 列），其餘為有限數字。`bar`／`line` 可用多個數值欄當多系列；`pie` 只接受單一數值欄；`scatter`／`histogram` 請用 `--data`。

其他選項：`--type`（預設 `bar`）、`--output`（必填，`.png` 或 `.svg` 決定格式）、`--title`、`--x-label`、`--y-label`、`--width`（2..30 吋）、`--height`（1..30 吋）、`--dpi`（72..600）、`--theme light|dark`。

成功時 stdout 輸出單一 JSON：`{"ok": true, "output": "/vault/attachments/chart.png", "format": "png", "chart_type": "bar", "bytes": ...}`；驗證失敗時 stderr 輸出 `{"ok": false, "error": {"code": "...", "message": "..."}}`，exit code 2（驗證）、3（缺少 matplotlib）、1（寫入／渲染失敗）。錯誤代碼包含 `invalid_output_path`、`invalid_input_path`、`invalid_arguments`、`invalid_option`、`invalid_data`、`matplotlib_unavailable`、`output_write_failed`。

### 範例：CSV → PNG（預設 bar）

`data.csv`（放在 vault 的 `00-inbox/`；第一欄標籤、第二欄數值，表頭名稱作為系列名稱）：

```csv
月份,字數
一月,1200
二月,1800
三月,1500
```

```shell
timeout 60s docker run --rm --read-only --tmpfs /tmp:rw,nosuid,nodev,size=256m \
  --cap-drop ALL --security-opt no-new-privileges --network none \
  --memory 512m --cpus 1 --pids-limit 128 --user "$(id -u):$(id -g)" \
  -v "$VAULT":/vault:rw yabomish/tools:local \
  python chart.py --input /vault/00-inbox/data.csv --output /vault/attachments/chart.png
```

```markdown
![[chart.png]]
```

### 範例：長條圖 → PNG

```shell
VAULT="${VAULT:-$HOME/Vault}"

timeout 60s docker run --rm \
  --read-only \
  --tmpfs /tmp:rw,nosuid,nodev,size=256m \
  --cap-drop ALL \
  --security-opt no-new-privileges \
  --network none \
  --memory 512m --cpus 1 --pids-limit 128 \
  --user "$(id -u):$(id -g)" \
  -v "$VAULT":/vault:rw \
  yabomish/tools:local \
  python chart.py \
    --type bar \
    --title "每週寫作字數" \
    --x-label "星期" --y-label "字數" \
    --data '{"labels":["一","二","三","四","五"],"values":[1200,1800,1500,2200,900]}' \
    --output /vault/attachments/chart.png
```

在 vault 筆記中以 Obsidian 嵌入（`attachments/` 是 vault 內相對路徑）：

```markdown
![[chart.png]]
```

### 範例：折線圖 → SVG 與多系列

```shell
timeout 60s docker run --rm --read-only --tmpfs /tmp:rw,nosuid,nodev,size=256m \
  --cap-drop ALL --security-opt no-new-privileges --network none \
  --memory 512m --cpus 1 --pids-limit 128 --user "$(id -u):$(id -g)" \
  -v "$VAULT":/vault:rw yabomish/tools:local \
  python chart.py \
    --type line \
    --title "候選排序命中率" \
    --data '{"labels":["1月","2月","3月"],"series":[{"name":"注音","values":[72,78,81]},{"name":"無蝦米","values":[65,70,76]}]}' \
    --output /vault/attachments/hit-rate.svg
```

```markdown
![[hit-rate.svg]]
```

### 範例：圓餅圖與直方圖

```shell
# 圓餅圖
timeout 60s docker run --rm --read-only --tmpfs /tmp:rw,nosuid,nodev,size=256m \
  --cap-drop ALL --security-opt no-new-privileges --network none \
  --memory 512m --cpus 1 --pids-limit 128 --user "$(id -u):$(id -g)" \
  -v "$VAULT":/vault:rw yabomish/tools:local \
  python chart.py --type pie \
    --title "字碼來源比例" \
    --data '{"labels":["CIN","詞庫","手動"],"values":[55,35,10]}' \
    --output /vault/attachments/sources.png

# 直方圖（--data - 從 stdin 讀 JSON）
printf '%s' '{"values":[12,18,20,22,25,31,33,35,40,44,48]}' | \
timeout 60s docker run --rm -i --read-only --tmpfs /tmp:rw,nosuid,nodev,size=256m \
  --cap-drop ALL --security-opt no-new-privileges --network none \
  --memory 512m --cpus 1 --pids-limit 128 --user "$(id -u):$(id -g)" \
  -v "$VAULT":/vault:rw yabomish/tools:local \
  python chart.py --type histogram --bins 6 \
    --title "打字間隔分布" \
    --data - \
    --output /vault/attachments/intervals.png
```

```markdown
![[sources.png]]
![[intervals.png]]
```

## Mermaid

映像安裝 `mmdc`（`@mermaid-js/mermaid-cli`）與 chromium。把 `.mmd` 原始檔與輸出都放在 vault 的 `attachments/`，這樣唯讀根目錄與 tmpfs `/tmp` 下不需要其他掛載：

```shell
cat > "$VAULT/attachments/flow.mmd" <<'EOF'
flowchart LR
  A[按鍵] --> B[組字]
  B --> C[候選]
EOF

timeout 60s docker run --rm \
  --read-only \
  --tmpfs /tmp:rw,nosuid,nodev,size=256m \
  --cap-drop ALL \
  --security-opt no-new-privileges \
  --network none \
  --memory 512m --cpus 1 --pids-limit 128 \
  --user "$(id -u):$(id -g)" \
  -v "$VAULT":/vault:rw \
  yabomish/tools:local \
  mmdc -p /etc/mermaid-puppeteer.json \
       -i /vault/attachments/flow.mmd \
       -o /vault/attachments/flow.png \
       -b transparent -s 2
```

```markdown
![[flow.png]]
```

`mmdc` 的實際輸出格式與參數以 build 後的映像內 `mmdc --help` 為準。

## Pandoc

映像含 Debian 的 `pandoc`（未安裝 LaTeX，因此不提供 PDF 輸出；可用原生格式如 docx／html）：

```shell
timeout 60s docker run --rm \
  --read-only \
  --tmpfs /tmp:rw,nosuid,nodev,size=256m \
  --cap-drop ALL \
  --security-opt no-new-privileges \
  --network none \
  --memory 512m --cpus 1 --pids-limit 128 \
  --user "$(id -u):$(id -g)" \
  -v "$VAULT":/vault:rw \
  yabomish/tools:local \
  pandoc /vault/note.md -o /vault/attachments/note.docx
```

## Docker 不存在時：`docker_unavailable`

呼叫端（`yabomish-vault` skill／`create_chart`）在執行前應檢查 Docker engine 是否可用。若 `docker info` 失敗或 Docker 未安裝，**不要自動啟動 Docker／Colima daemon**，改回傳結構化警示，例如：

```json
{
  "ok": false,
  "caveat": {
    "code": "docker_unavailable",
    "message": "Docker daemon 無法連線（未安裝或未啟動）；未自動啟動 Colima。請手動啟動 Docker／Colima 後重試。"
  }
}
```

這個情況不是圖表資料錯誤：只提示使用者手動啟動 Docker／Colima 後重試，不自動啟動 daemon，也不在 host 改用 Python／matplotlib 作為 fallback（`chart.py` 僅支援容器內的 `/vault` 路徑與隔離環境）。

## 測試

不需要 Docker 或 matplotlib 的靜態／CLI 測試：

```shell
python3 tools/test_docker_tools.py -v
python3 docker/tools/chart.py --help
```

測試涵蓋：Dockerfile 非 root、唯讀友善環境、版本釘選、無憑證／docker socket；`chart.py` 無 eval／shell 與延遲匯入 matplotlib；拒絕非法輸出路徑（含 `..`、同名前綴、symlink 逃脫）、非法圖表類型、非法資料與非有限數；README 的安全旗標與 `docker_unavailable` 約定。

## 已驗證／尚未驗證（2027-01-02）

已驗證（Colima 0.10.3 + Docker 29.5.2，vault 位於 Colima 共享的 `$HOME` 下）：
- `docker build -t yabomish/tools docker/tools` 成功，基礎映像 digest 已釘選。
- 硬化 `docker run --rm --read-only --tmpfs /tmp:... --cap-drop ALL --security-opt no-new-privileges --network none --memory 512m --cpus 1 --pids-limit 128 --user "$(id -u):$(id -g)" -v "$VAULT":/vault:rw yabomish/tools python chart.py --input /vault/00-inbox/data.csv --output /vault/attachments/chart.png` 成功輸出 PNG（1185×660、11,729 bytes）。
- `chart.py` CLI 錯誤驗證（見 `tools/test_docker_tools.py` 33 tests）。

尚未實測：
- `chart.py` SVG 輸出、CJK 字型（Noto CJK）實際渲染、pandoc 轉檔與 `mmdc` mermaid 渲染。
- 在 `/tmp` 掛載 vault 的注意事項：Colima 預設共享 `$HOME`，不共享 host `/tmp`；vault 應放在使用者家目錄（或 Colima 明確共享路徑），否則容器內 `/vault` 會是空的。
