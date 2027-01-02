# 2027-01-02 #107 App／Prefs／MCP Sidecar 整合

## 已完成
- **Prefs schema（103 鍵）**
  - `mcpEnabled` Bool 預設 false。
  - `mcpPort` Int 預設 8080，合法 1024–65535；無效值讀寫皆回落 8080。
  - `mcpVaultPath` String 預設空字串；需存在、目錄、可寫。
  - `YabomishPrefs`/`PrefsStore` 同步存取與 `postChange()`；`tools/gen_prefs_table.py`、`docs/settings-schema.json`、`docs/settings-reference.md`、`tools/test_yabomishctl.py` 同步。
- **設定 UI：設定 → 輸入 → 本機 MCP 工具伺服器**
  - 啟用開關、埠號欄位＋套用驗證、Vault 根目錄 NSOpenPanel／路徑顯示／清除、伺服器 URL。
  - 一鍵複製 URL 與 `mcpServers` JSON（只複製，不改任何 agent 設定）。
  - 明確顯示僅限 `127.0.0.1`／localhost、tunnel 預設關閉與警告；Python／helper／vault 狀態提示。
- **Sidecar 生命週期 `McpSidecarController`**
  - 僅 app 啟動與 `prefsChanged` 時評估，不在打字熱路徑啟動；單一實例；設定變更先 terminate 舊 process 再啟動。
  - 條件：enabled && vault 目錄存在可寫 && 埠號合法 && `Contents/Resources/yabomish_mcp.py` 存在；以 `/usr/bin/env python3` 啟動，參數 `--port`／`--vault`／`--audit-log <sharedDir>/mcp_audit.jsonl`。
  - 停用／無效設定／螢幕鎖定／`shutdown()`（`applicationWillTerminate`）終止；不自動開 tunnel／port forwarding。
  - helper/Python 缺失、啟動失敗、helper 意外退出只寫狀態與 DebugLog，不 crash；不記錄選取／context 全文。
- **Bundling**
  - `yabomish.sh`（full/min/nano/dev）與 `tools/release.sh` 將 `tools/yabomish_mcp.py` 打包到 IM `Contents/Resources/`。
- **測試**
  - `tools/gen_prefs_table.py --check`：OK（103 鍵）。
  - `tools/test_yabomishctl.py`：22 passed（MCP schema 鍵／範圍／驗證）。
  - `tools/test_yabomish_mcp.py`：41 passed（新增 parent-pid watchdog 測試；AppIntegrationSourceTests 更新）。
  - Swift `testMcpSidecarPlanner`：決策矩陣、vault-less args／parent-pid／audit／port 邊界。
  - `xcrun swiftc -parse` touched Swift files OK。

## Reviewer #1 findings 修正（Reviewer107）
- **Orphan 防護**：helper 新增 `--parent-pid` watchdog（父程序消失 0.5s 內 `os._exit(0)`），sidecar 傳入 IM process PID；即使 IM crash／`kill -9`／install killall 也不留孤兒。測試 `test_parent_pid_watchdog_exits_when_parent_dies` 實測父程序 SIGKILL 後 healthz 關閉。
- **Vault-less 啟動**：抽純邏輯 `McpSidecarPlanner`：`mcpVaultPath` 空仍 `.ready`（省略 `--vault`），get_selection/get_context 可用、vault 工具回 `vault_unavailable`；UI/schema/README 文案一致。
- **真實 health 狀態**：Prefs UI 以 `GET /healthz` 每 1.5s probe（`.task(id:)`），顯示執行中／尚未連線／等待中；不再只憑設定顯示綠色。
- **埠號草稿**：移除 `.onChange(of: store.generation)` 重置；只有草稿無效時跟隨 `store.mcpPort`，不再因切換開關丟失輸入；不再因每個 broadcast 重跑 python probe。
- **Search index**：`ContentView.settingIndex` 加「本機 MCP 工具伺服器」搜尋條目（mcp/vault/localhost/tunnel/port/107）。
- **Tests**：新增 Swift `testMcpSidecarPlanner`（決策／vault-less／args／parent-pid／port 邊界）與 Python 41 tests；source-string contract 改檢查 planner 行為檔案（full behavioral lifecycle 由 live e2e 覆蓋）。

## 實機 e2e（2027-01-02）
- `YABOMISH_DEV=1 ./yabomish.sh build full` + `install` 成功；dev app `~/Library/Input Methods/YabomishDev.app/Contents/Resources/yabomish_mcp.py` 存在（66,371 bytes）。
- dev prefs 寫入 `mcpEnabled=true`、`mcpPort=18765`、`mcpVaultPath=~/yabomish-mcp-live-vault`，送 `prefsChanged` 後：
  - sidecar 程序實際啟動：`Python .../YabomishDev.app/Contents/Resources/yabomish_mcp.py --port 18765 --vault ... --audit-log .../YabomishDev/mcp_audit.jsonl`
  - `GET http://127.0.0.1:18765/healthz` → `{"ok":true,"service":"yabomish-mcp","status":"ok"}`
  - MCP `initialize` → protocolVersion 2025-03-26、serverInfo yabomish-mcp 0.1.0；`tools/list` → append_inbox, create_chart, get_context, get_selection, search_vault。
  - `append_inbox` → `00-inbox/live-e2e.md` 實際生成（status: draft）。
  - disable（`mcpEnabled=false` + prefsChanged）→ helper 程序終止、port 18765 連線拒絕；重新 enable → helper 再啟動、healthz OK。
  - 輔助 MCP smoke（Docker 可用時）`create_chart` → `attachments/e2e.png` 實際 PNG 10,679 bytes、`![[e2e.png]]`；`get_selection`/`get_context`/`search_vault` 以 context override 測試通過。
- 尚待：真實第三方 MCP client（Claude Code／Codex／pi 等）與 Prefs UI 視覺操作；osascript/AX live 選取擷取需使用者按 Aux 權限。

## 最終建置與 sidecar e2e（parent-pid／vault-less／kill -9）
- `./yabomish.sh build full`／`build nano`／`YABOMISH_DEV=1 build full`：全部成功。
- `./yabomish.sh test`：Swift **1664 passed, 0 failed**；Python yabomishctl 22、skill-workflow 7、personal 7、MCP helper 41 tests 全數通過。
- dev install 後 sidecar helper 實際啟動 args：
  `yabomish_mcp.py --port 18765 --parent-pid 82345 --vault ~/yabomish-mcp-live-vault --audit-log .../YabomishDev/mcp_audit.jsonl`
- vault-less：清空 `mcpVaultPath` → helper 重啟 args **省略 `--vault`**、healthz OK；`append_inbox` 回結構化 `vault_unavailable: vault is not configured`（get_selection/get_context 仍可用）。
- `kill -9` IM app（PID 82345）後 2 秒內 helper 自動退出、port 18765 連線拒絕；重新 install 後新 helper 以新 `--parent-pid 83026` 啟動、healthz OK。
- 先前的舊版 orphan（PID 72636，無 parent-pid 的舊 build）已手動終止；新版 watchdog 防止同類情況。
- 尚待：Prefs UI 視覺操作驗收、真實第三方 MCP client（Claude Code／Codex／pi 等）與實機 AX 權限；helper 以 `YABOMISH_MCP_CONTEXT_FILE`/mock 測試 selection→context→search→append→review 流程。
