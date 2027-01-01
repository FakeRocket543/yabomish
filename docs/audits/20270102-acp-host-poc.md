# 2027-01-02 報告：輸入法 ACP host POC（omp handshake＋授權能力；#103）

## 目的
驗證 Yabomish 作為 ACP host 的技術可行性：指定 omp／pi、stdio ACP handshake、指紋／密碼授權能力，以及 Docker＋tsnet 沙箱設計。POC 腳本：`tools/acp_host_poc.swift`。

## 重現方式
```bash
xcrun swiftc -parse-as-library -target arm64-apple-macos14.0 \
  tools/acp_host_poc.swift -o /tmp/acp_poc
/tmp/acp_poc
# 或指定：/tmp/acp_poc /Users/fl/.local/bin/omp --mode acp
```

## 本機實測（macOS 27.3.1，2027-01-02）
```
LocalAuthentication biometric=true type=1 deviceOwnerAuthentication=true
ACP initialize OK: protocolVersion=1 agent=omp version=19.9.1 authMethods=["agent"] capabilities=["loadSession", "mcpCapabilities", "promptCapabilities", "sessionCapabilities"]
```
- `omp` `/Users/fl/.local/bin/omp` v19.9.1 支援 `--mode acp`；stdio 新行 JSON-RPC 2.0 initialize 成功：
  - `protocolVersion: 1`
  - `agentInfo {name: "omp", version: "19.9.1"}`
  - `authMethods: ["agent"]`（使用 `~/.omp` 既有 provider keys／OAuth）
  - `agentCapabilities`: `loadSession`、`mcpCapabilities`（http/sse）、`promptCapabilities`（embeddedContext/image）、`sessionCapabilities`（list/fork/resume/close/title）
  - POC 只送 initialize，不建立 session、不送 prompt、不執行工具，讀到回應即終止子程序。
- `pi`：PATH 上是 cmux wrapper shim，實際執行回 `Configured agent is unavailable. Install it or check command configuration.`；本機目前不可用，但可作 allowlist preset（若使用者安裝）。
- `LocalAuthentication`：`deviceOwnerAuthenticationWithBiometrics` 可用（biometryType 1 = Touch ID）且 `deviceOwnerAuthentication` 可用（Touch ID＋系統密碼 fallback）。
- 環境：`docker` `/opt/homebrew/bin/docker`、`colima` `/opt/homebrew/bin/colima`、`go` `/opt/homebrew/bin/go` 存在；**Colima Docker daemon 目前未啟動**（`~/.colima/default/docker.sock` 不存在）；`tailscale` 已連線 tailnet；`container` CLI 未安裝。

## 可行性
- **ACP host 技術可行**：輸入法可用 `Process` 啟動 allowlist agent（stdin/stdout pipes），實作 initialize→authenticate→session/new→session/prompt→session/cancel 與 `session/update`、`session/request_permission`。本機 omp handshake 已驗證。
- **授權可行**：`LAContext.evaluatePolicy(.deviceOwnerAuthentication, ...)` 可用指紋或密碼 gate；需在正式 POC 以 App bundle 測試實際 OS prompt 與 fallback。
- **Docker＋tsnet**：設計已補在 issue #103 正文；容器隔離 agent、不掛 host socket／家目錄／SSH key；容器內以 ephemeral tagged tsnet 身分（userspace networking、免 TUN）建 egress proxy，依 ACL 存取指定 peer；跨裝置／副作用動作仍需 ACP permission＋指紋／密碼。Docker/tsnet POC 因 Colima daemon 未啟動、無 tsnet auth key，尚未實跑容器路徑。

## 風險與必備護欄（正式整合前）
1. 專用入口／面板，不自動送剪貼簿或選取文字；send prompt 與每個副作用 permission 都需生物辨識／密碼授權（deny 預設）。
2. 安全 args：`--approval-mode=always-ask --no-pty --untrusted-project --cwd <安全目錄>`，禁用 `--auto-approve`／`yolo`；allowlist 執行檔；不經 shell 拼接；逾時／取消／container kill；成本上限（`--max-cost`／`--max-time`）。
3. 容器：digest pin、非 root、read-only rootfs、tmpfs、cap-drop ALL、no-new-privileges、seccomp/AppArmor、資源限制；禁止 host network/PID/IPC、docker.sock、host 家目錄／`~/.omp`／SSH key。
4. tsnet：專用 ephemeral tag `tag:yabomish-acp`；ACL 只允許指定 peer/port；不 advertise host subnet/exit node；不沿用 host Tailscale 身份。
5. 憑證（provider key／OAuth／tsnet key）注入限 tmpfs／env，session 結束銷毀；audit log 不含密碼／token；agent 輸出在獨立面板，結果寫回／貼上需明確操作。

## 結論
- **yes，輸入法可作為 ACP host，且 omp handshake＋Touch ID／密碼能力已在本機驗證**；正式整合屬高風險功能，需依 #103 的 Docker＋tsnet＋授權閘門逐步 POC（容器 ACP／permission／tsnet ACL 尚未實測）。
- 相關：#102（AFM 系統工具）、#103（本 POC 與 Docker/tsnet 設計）。
