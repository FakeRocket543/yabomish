---
name: yabomish-vault
description: 當使用者在任何 App 打 ,,vault、,,report、,,notion，或要把選取文字寫進 vault、做深入報告、做圖表時使用。會連 Yabomish 本地 MCP，讀取選取文字與 context，搜尋 vault，把 draft 寫到 00-inbox/，必要時用 Docker 執行 yabomish/tools 畫圖。
---

# Yabomish Vault

這個 skill 讓 agent 透過 Yabomish 本地 MCP 接住輸入法的選取文字，搜尋既有 vault，寫入 draft，並用 Docker 產生圖表。

## 觸發方式

使用者用輸入法打 `,,vault`、`,,report`、`,,notion`，或要求把選取文字寫進 vault、做深入報告、做圖表時，套用此流程。觸發詞：`,,vault`、`,,report`、`,,notion`。

## 硬性規則

1. **先讀 context**：任何動作之前，永遠先呼叫 `get_selection` 與 `get_context`。不要猜測使用者在看什麼、選了什麼，也不要自行編造選取文字或 context。
2. **先搜再寫**：寫入任何內容之前，永遠先呼叫 `search_vault` 查詢相關既有 note。不要憑空編造連結，只連到你實際在 vault 找到的 note。
3. **只寫 inbox draft**：只寫到 `00-inbox/`，每篇帶 YAML frontmatter `status: draft`。不要直接建立或修改正式 note，也不要移動／改名既有正式 note；留給使用者 review 後自行整理。
4. **連結格式**：內部連結用 `[[Note]]`，外部連結用 `[text](url)`。絕不碰 `.obsidian/` 下的任何檔案。
5. **圖表一律用 Docker**：不要在 host 跑 Python，也不要用 host Python 產生圖表。必須依 `docker/tools/README.md` 的硬化參數（`--read-only`、`--tmpfs /tmp`、`--cap-drop ALL`、`--security-opt no-new-privileges`、`--network none`、資源上限、`--user`、host `timeout`）以 `docker run --rm ... -v <vault>:/vault:rw yabomish/tools python chart.py ...` 產生圖表，圖存到 `attachments/`，Markdown 用 `![[chart.png]]` 嵌入。
6. **回覆輸入法只給摘要**：完成後只回傳精簡摘要與檔案路徑給輸入法，不要把整份報告貼回候選窗。
7. **MCP 連不到就明說**：連不到本地 MCP（例如在雲端 agent 執行）時，直接告訴使用者需要用 tunnel 或改用本地 CLI；不要猜測、不要偽裝成功、不要默默失敗。

## 工作流程

1. 呼叫 `get_selection` 取得使用者選取的文字。
2. 呼叫 `get_context` 取得所在 App 與上下文。
3. 呼叫 `search_vault` 搜尋 vault 內相關 note，記下實際存在的 note 名稱。
4. 撰寫 Markdown draft：只寫到 `00-inbox/`，frontmatter 含 `status: draft`，內部連結只使用步驟 3 找到的 `[[Note]]`，外部來源用 `[text](url)`。
5. 呼叫 `append_inbox` 寫入 draft。
6. review：回覆使用者摘要與檔案路徑，等待使用者 review；不要自行升級成正式 note。

Draft 範例：

```markdown
---
status: draft
source: yabomish-vault
---

# 主題

摘要與說明，內部連結 [[既有Note]]，外部來源 [標題](https://example.com)。
```

## 圖表

圖表只能透過容器執行，例如：

```bash
timeout 60s docker run --rm --read-only --tmpfs /tmp:rw,nosuid,nodev,size=256m --cap-drop ALL --security-opt no-new-privileges --network none --memory 512m --cpus 1 --pids-limit 128 --user "$(id -u):$(id -g)" -v <vault>:/vault:rw yabomish/tools python chart.py --input /vault/00-inbox/data.csv --output /vault/attachments/chart.png
```

- 產物存到 `<vault>/attachments/chart.png`，在 draft 中用 `![[chart.png]]` 引用。
- 不要在 host 執行 Python，也不要改用 host Python 當 fallback；Docker 或 `yabomish/tools` image 不可用時，告訴使用者需要先安裝／更新 Docker 或 image，不要改跑主機腳本。

## 連不到本地 MCP 時

若 `get_selection`、`get_context`、`search_vault`、`append_inbox` 等本地 MCP 工具無法連線（常見於雲端 agent），停止流程並告訴使用者：需要設定 tunnel 連回本機 Yabomish 本地 MCP，或改用本地 CLI 操作。不要猜測選取內容、不要假裝已寫入、不要無聲失敗。

## 安裝與更新

1. 安裝：執行 `npx skills add yabomish/vault`，或在 agent 對話中輸入 `/install yabomish-vault`。
2. 載入：確認 agent 已載入 `yabomish-vault`，且 Yabomish 本地 MCP 可連線；若直接從 repo 使用，指向 `skills/yabomish-vault/`。
3. 更新：以 `git pull` 或重新執行安裝命令更新；要 fork 可把 repo remote 指向自己的 fork 再 pull。skill 是純文字檔，更新不需要重裝 Yabomish App。

版本相容性：此 skill 依賴 Yabomish 本地 MCP 的 `get_selection`、`get_context`、`search_vault`、`append_inbox` 工具與 `yabomish/tools` Docker image。若所用 Yabomish 版本缺少這些工具或 image，先更新 App／image，再使用此 skill。本 repo 未逐一驗證所有 agent 與版本，不宣稱特定 agent 或版本一定支援；實際以 agent 能否載入 `SKILL.md` 並連上本地 MCP 為準。
