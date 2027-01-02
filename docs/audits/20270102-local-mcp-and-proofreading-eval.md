# 2027-01-02：#107 本地 MCP helper／#91 校訂評估進度

## #107 本地 MCP helper（standalone）
- 新增：`tools/yabomish_mcp.py`（stdlib only）、`tools/test_yabomish_mcp.py`。
- 啟動：`python3 tools/yabomish_mcp.py --port 8765 --vault /path/to/vault [--token-file FILE | YABOMISH_MCP_TOKEN] [--audit-log PATH]`；只綁 `127.0.0.1`，`--port 0` 可測試；`--token` 僅保留明確 dev 用途（避免密鑰常駐 argv）。
- 協定：`POST /mcp` JSON-RPC 2.0 streamable HTTP（`initialize`、`notifications/initialized` → 202、`ping`、`tools/list`、`tools/call`）；`GET /healthz`；`--token-file`／`YABOMISH_MCP_TOKEN` 設 BEARER 驗證（tunnel 用），`/mcp` 驗證、`/healthz` 公開（仍驗 localhost Host／Origin）。
- 五工具白名單（無任意 shell／任意讀寫路徑）：
  - `get_selection`：目前 App 選取文字＋ App／bundleId；支援 `YABOMISH_MCP_CONTEXT_FILE` 測試 override；live macOS 以 osascript／AX best-effort，安全輸入開啟或失敗回空；長度限制、不落 log。
  - `get_context`：App／bundleId／視窗標題／選取摘要／recentInput（上限）；安全輸入時清空；TTL 快取；不寫 log。
  - `search_vault`：只搜 vault 內 `.md`，忽略 `.obsidian`／隱藏目錄與逃逸 symlink；casefold 標題／全文；只回相對路徑＋snippet＋結果上限。
  - `append_inbox`：只寫 `00-inbox/*.md`，YAML frontmatter `status: draft`；拒絕 `..`／symlink／隱藏／非 `.md`；原子 temp+link 不覆寫，0600；回相對 path。
  - `create_chart`：白名單 bar/line/pie/scatter/histogram 與參數，輸入只能 CSV 在 vault 內或 JSON stdin；先 `docker info` 3s 預檢，Docker 不可用回結構化 `docker_unavailable`（不啟動 Colima）；可用時以 arg list 跑硬化 `docker run --rm --read-only ...`（無 shell、60s timeout、只掛 vault），回相對 path＋`![[name]]`。
- 結構化錯誤：`vault_unavailable`、`docker_unavailable`、`not_found`、`permission_denied`、`invalid_arguments`、`invalid_output_path` 等；不外洩 host 絕對路徑／憑證。
- 安全強化（依 `McpProofreaderReviewer` findings）：
  - `/mcp`、`/healthz` 驗證 `Host`／`Origin` 只允許 localhost（防 DNS rebinding）；`--token` 改建議 `--token-file`／`YABOMISH_MCP_TOKEN`。
  - `create_chart`：`data` 模式加 `-i`（Docker stdin 才會通）；先 `docker image inspect yabomish/tools` 確認映像存在、加 `--pull=never`（不隱式拉取同名映像）；逾時以 `--name` 記錄並 `docker rm -f` 清理容器。
  - `secure=true` context 連 app／bundleId／windowTitle 一併清空；`append_inbox` 無 hardlink fallback 寫入失敗會移除半成品；JSON-RPC 帶 `id` 的 `notifications/*` 回 method-not-found、無 id 且版本錯誤回 Invalid Request id null；width/height 巨大整數轉 float 防 OverflowError。
- 驗證：
  - `python3 tools/test_yabomish_mcp.py`：**36 tests OK**（protocol/auth/loopback bind、Host/Origin DNS rebinding、context/secure suppression、vault search/append 安全與併發、fallback 寫入失敗清理、chart 硬化命令＋image inspect＋逾時清理＋`docker_unavailable`、audit hygiene、完整 selection→context→search→append→review-like flow）。
  - 本機 smoke（臨時 vault＋context JSON）：`initialize` protocolVersion `2025-03-26`；`tools/list` 五工具；`get_selection`/`get_context` 回測試 context；`search_vault` 找到 `Note.md` 且未漏出 `.obsidian`；`append_inbox` 產生 `00-inbox/<name>.md` 且含 `status: draft`；`create_chart` 因 Docker daemon 不可用回 `docker_unavailable`；audit 5 行且不含選取文字。
- 尚未完成（#107 保持 open）：
  - 接進 Yabomish App／選單／設定頁（開關、MCP URL 顯示／複製、vault root 選擇、停用／鎖定時關閉）。
  - 實機 AX／osascript 權限與 `ioreg` 安全輸入擷取（測試用 override/mock subprocess）。
  - 真實第三方 MCP client（Claude Code／Codex／pi 等）與 #108 agent 流程；本輪僅 JSON-RPC HTTP client smoke。

## #91 校訂評估
- 已有（#89）：`InputProofreader` deterministic 規則、`proofreadEnabled` 設定（預設關）、`engineDidShowProofHint` 沿用 code hint HUD 路徑、`Prefs` 開關。
- 本輪新增／修正（依 reviewer findings）：
  - `YabomishIM/Tests/test_proofreading_eval.swift`：固定 15 案例（正確詞／禮貌重疊詞／長詞、重複字／虛詞／重複詞／未知詞重複／英文重複、錯字未知詞、專有名詞軟提示、非虛詞兩字重複 OOV、中英混排、code-switch、標點、空字），每案例注入 deterministic token 序列＋固定 lexicon；**精確**比對 issue 陣列、issue 數、false positives=0、misses=0、mismatches=0，並斷言軟提示含「仍可送出」。
  - 評估發現並修正：`打打打` 被 NLTokenizer 切成 `打打`＋`打`，原本除 repeatedCharacters 外還會多一則 `unknownWord` 雜訊；`InputProofreader` 改以「實際被 step 1/2 標記的重複字元／重複 token」集合抑制多餘 OOV，不再用 token 形狀猜測（保留「猩猩」未被重複規則標記時仍可報 OOV，也抑制未知重複詞「火星 火星」的第二則 OOV）。
- 評估報告：
  - 案例數 15；總 issues 8；false positives **0**、misses **0**、exact mismatches **0**；soft hint（「仍可送出」）1（台積電專有名詞案例，屬容許柔和提示）。
  - 延遲（本機獨立 measure，15 案例各 20 次，`swiftc -O`，deterministic tokenizer）：平均 **0.002 ms**、最大 **0.007 ms**；另含 NLTokenizer 分詞的 smokey 量測先前約 0.164 ms 平均／0.564 ms 最大，仍遠低於打字互動閾值。
- 引擎／設定路徑測試：`testProofreadingEngineHintGate` 驗證 `proofreadEnabled=true` 時 `_commitText("打打打")` 透過 `engineDidShowProofHint` 發出「可能重複」提示；`false` 時不發提示；安全輸入時抑制。
- 驗證：`./yabomish.sh test`：**1531 passed, 0 failed**（新增 eval 案例、引擎 gate 與既有校訂測試全部通過）。
- 尚未完成（#91 保持 open）：實機 UI e2e 提示出現／消失／不搶焦點、AFM 校訂獨立開關（依賴 #90 AFM 校訂）、可選接受／忽略互動。

## 驗證指令
- `python3 tools/test_yabomish_mcp.py` → 36 OK
- `python3 tools/test_vault_skill.py -q` → 16 OK
- `python3 tools/test_docker_tools.py -q` → 33 OK
- `./yabomish.sh test` → 1531 passed, 0 failed
- `./yabomish.sh build full`／`build nano` → OK（reviewer findings 修正後重建）
