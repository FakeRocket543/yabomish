# yabomish-vault

`yabomish-vault` 是 Yabomish 的純文字 agent skill（`SKILL.md`），讓 agent 透過本地 MCP 讀取輸入法選取文字與 context、搜尋 vault、把 draft 寫進 `00-inbox/`，必要時用 Docker 產生圖表。可直接 fork、版本控管與 `git pull` 更新。

## 安裝三步驟

1. 安裝 skill：`npx skills add yabomish/vault`，或在 agent 對話中輸入 `/install yabomish-vault`。
2. 確認載入：agent 已載入 `yabomish-vault`，且 Yabomish 本地 MCP 已連線；若從 repo 使用，路徑為 `skills/yabomish-vault/`。
3. 更新：`git pull` 或重新執行安裝命令；fork 可把 remote 指向自己的 fork。skill 為純文字，更新不必重裝 Yabomish App。

## 觸發詞與用途

- `,,vault`：把選取文字整理成 draft 寫進 vault 的 `00-inbox/`。
- `,,report`：搜尋 vault 並做深入報告，寫成 draft。
- `,,notion`：整理選取內容並寫入 inbox draft。
- 也支援選取文字寫入 vault、深入報告、圖表等需求。

所有寫入都只到 `00-inbox/` 且帶 `status: draft`；agent 完成後只回摘要與檔案路徑給輸入法，完整報告留在 vault。

## 相容性與限制

- 需要 Yabomish 本地 MCP 工具 `get_selection`、`get_context`、`search_vault`、`append_inbox`，以及 `yabomish/tools` Docker image 才能畫圖。
- 圖表必須用 `docker run --rm ... -v <vault>:/vault:rw yabomish/tools python chart.py ...` 並加上 `docker/tools/README.md` 的硬化參數（`--read-only`、`--tmpfs /tmp`、`--cap-drop ALL`、`--security-opt no-new-privileges`、`--network none`、記憶體／CPU／PIDs 上限、`--user`、host `timeout`），不可在 host 跑 Python。
- 連不到本地 MCP（例如雲端 agent）時，需要 tunnel 回本機或改用本地 CLI。
- 本 repo 未逐一驗證所有 agent／版本，不宣稱特定 agent 必可用；實際以能否載入 `SKILL.md` 並連上本地 MCP 為準。
- 端對端 MCP 流程（`get_selection` → `get_context` → `search_vault` → 撰寫 → `append_inbox` → review）尚未在此變更中執行，需在已連線本地 MCP 的環境驗證。

## 檔案

- `skills/yabomish-vault/SKILL.md`：agent 使用的 skill 本體。
- `tools/test_vault_skill.py`：frontmatter 與規則 lint 測試。

驗證方式：

```bash
python3 tools/test_vault_skill.py -v
```
