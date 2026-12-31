# IME 安全性測試與威脅研究

日期：2026-12-31  
分支：`security/ime-hardening`（已併入 `main`；base：`69cacfe`）

## 測試範圍

針對使用者提出的攻擊面實測與修補：

1. 惡意 CIN 字表是否可執行程式碼
2. 畸形 CIN / 二進位字表是否可 crash 或耗盡資源
3. skill / `yabomishctl` 是否可被誘導執行 shell、讀取敏感鍵或改寫設定檔
4. `debug.log`、`freq.db` 是否會把密碼／信用卡等輸入留存
5. 語料下載／解壓是否可覆寫 `commands.json` 等設定以取得指令執行
6. macOS 輸入法相關攻擊面：密碼欄位、Secure Event Input、簽章、IME 偽冒

## 本輪修復

- **語料 zip 白名單**（`DataDownloader.swift`）：只接受 `Bigram/Trigram/Word/…` 語料檔、`terms_*.bin`、`emoji_char_map.json`、`region_*.txt`；拒絕 `commands.json`、`ai-endpoints.json`、snippets、Plugins 與任何含路徑／`..`／反斜線項目。解壓 staging 搬移前再驗一次，避免下載內容覆寫設定或注入 `shell` 指令。
- **AI Keychain 帳號綁定**（`CommaCommandRunner.authorizedKeyAccount`／`LLMCommandCoordinator.runAIHTTP`）：`endpoint/<名稱>` 只在目標 Base URL 與該端點一致時才讀 Keychain，`default` 只在全域 Base URL 時使用；拒絕任意帳號名稱，避免被篡改的 `commands.json` preset 把已存 API key 外送到攻擊者 URL。
- **`,,RL` shell 提示與測試**：重載自訂指令後若含 shell 條目會提示數量；補上 `DataDownloader.hashMatches`（SHA-256 相符／不符／缺檔）、`FreqTracker.suppressRecording`、`CommaCommandRunner.shellCommandCount` 回歸測試；摘要見 `docs/security.md`。
- **CIN 資源上限**（`CINCompiler.swift`、`CINTable.swift`、`CINImportCoordinator.swift`）：統一 100 MB／500,000 行上限；匯入前先檢查檔案大小，編譯器與 fallback parser 都不讀超限檔案。
- **本機權限**（`Constants.swift`、`FreqStore.swift`）：Application Support 目錄收緊為 `0700`；`freq.db`／WAL／SHM、`commands.json`、`ai-endpoints.json`、`user_snippets.json`、`liu.cin`、`liu.bin`、`debug.log` 等敏感檔收緊為 `0600`。
- **Skill 邊界**：`skills/yabomish-settings/SKILL.md` 新增安全規則（不得自行 `--allow-risky`、不得修改 commands/AI/Plugins/skill、不得執行網路或 shell 腳本）；已註冊的 profile skill 改為固定版本 copy，不再 symlink 到工作 repo；`tools/test_skill_workflow.py` 新增危險指令掃描測試。
- **文件**：`docs/usage.md`、`README.md`、`YabomishPrefs/Resources/help.md`、網站手冊與 FAQ、`CHANGELOG.md` 更新安全／隱私說明與 debug log 警告。

## 攻擊方法研究（參考）

- **Citizen Lab／The Not-So-Silent Type（2024）**：多款雲端輸入法自訂加密協定可被網路攻擊者還原按鍵；顯示輸入法若把按鍵傳到雲端，加密設計本身即為攻擊面。
  - <https://citizenlab.ca/2024/04/vulnerabilities-across-keyboard-apps-reveal-keystrokes-to-network-eavesdroppers>
  - <https://dl.acm.org/doi/10.1145/3658644.3690302>
- **USENIX Security 2015《You Shouldn’t Collect My Secrets》**：IME 天生能取得完整輸入，個人化資料（字典、統計）是敏感資料洩漏面。
  - <https://www.usenix.org/system/files/conference/usenixsecurity15/sec15-paper-chen-jin.pdf>
- **macOS InputMethodKit sandbox escape（CVE-2026-112426，Merrick Hare，2026-10）**：沙盒 app 可在未取得權限下把自己註冊成系統輸入法，透過 `imklaunchagent` XPC endpoint 讀取／改寫任意 focused text field；Apple 已在後續 macOS 27 更新修補。此案例說明系統輸入法本身就擁有等同「讀取焦點欄位」的權限，必須信任簽章與 OS 版本。
  - <https://www.merrickhare.com/posts/2026-10-imklaunchagent-input-method-sandbox-escape.html>
- **Apple TN2150 / Secure Event Input**：密碼欄位透過 Secure Event Input 阻止第三方事件攔截；Chromium 曾回報「顯示密碼」切換時未維持 `TEXT_INPUT_FLAG_HAS_BEEN_PASSWORD`，使 active IME 可能在欄位切回可見時收到輸入。這類 OS／host app bug 不是輸入法可獨立修補的。
  - <https://developer.apple.com/library/archive/technotes/tn2150/>
  - <https://issues.chromium.org/issues/518058990>
  - <https://issues.chromium.org/issues/519233776>

## 實測結果

| 測試 | 方法 | 結果 |
|---|---|---|
| 惡意 CIN 內容 | `.cin` 塞 `$(touch marker)`、反引號、`; touch`、`<script>`，經 `CINTable.load(cinPath:)` 載入 | 通過：marker 檔 0 個、無 crash、payload 只當字面資料 |
| 畸形 CIN / bin | 亂數 bytes、NUL、截斷、假 entryCount、假 offset、錯誤版本（獨立 `CINTable` probe） | 通過：5 種輸入皆安全拒絕為空表、無 crash |
| CIN 超大檔 | unit test 用 sparse >100 MB 檔與超行數檔呼叫 `CINCompiler.compile` | 通過：回傳 0、不產生 bin |
| 語料 zip 覆寫 | 建構含 `commands.json` + `bigram.bin` 的 zip；另建合法白色名單 zip | 通過：惡意 zip 被拒且不寫 `commands.json`；合法 zip 正常解壓 |
| AI Keychain 目標綁定 | 單元測試：endpoint 相符／不符、default 相符／不符、任意帳號 | 通過：只有相符的 Base URL 才會回傳可讀取的 keyAccount；不符與任意帳號皆回 nil |
| 語料 SHA-256 | `testSecurityCorpusSHA256Verification`：相符／不符／缺檔 | 通過：相符才回 true，不符與缺檔回 false |
| 安全輸入字頻抑制 | `testSecuritySuppressedFrequencyRecording`：suppress 時 record/bigram/lookup/pin；解除後恢復 | 通過：抑制期間無 pin／無查字歷史、不影響排序；解除後正常記錄 |
| shell 重載警示 | `testSecurityReloadShellCommandCount`：shell（含殘缺）、text、open 混合 | 通過：計數 2，`,,RL` 會提示 shell 數量 |
| Skill CLI 安全 | `tools/test_skill_workflow.py`（風險鍵、敏感鍵、profile、命令範例）＋新增 skill 危險指令掃描 | 通過：既有 6 項＋新掃描皆 OK；不執行 `aiCommand`、`aiAPIKey` 不外洩 |
| Debug log 隱私 | 以 isolated `DebugLog` 編譯探針：`muted=true` 寫入信用卡樣本；再檢查檔案權限與 marker | 通過：muted 時 `bytes=0`；正常寫入 `mode=600`；信用卡字串未出現 |
| 字頻 DB 抑制 | 以 isolated `FreqTracker(dir:)`：`suppressRecording=true` 記錄 code/bigram/lookup；對照組關閉抑制 | 通過：抑制組 DB 無敏感字串；對照組可寫入，證明探針有效 |
| 目前設定與網路 | `yabomishctl get`、`lsof -nP -a -p <IM> -i`、`stat` | `debugMode=false`、`allowSecureInput=false`；IM 無對外 socket |
| 簽章 | `codesign --verify --deep --strict`、`spctl`、DMG `stapler validate` | local `/Library` build 簽章有效但不含公證（本機 `yabomish.sh` build）；`Yabomish-0.5.16.dmg` staple 驗證通過 |

## 殘餘風險與第二層攻擊可能

- **同使用者本機程式**：若攻擊者已以同一 macOS 帳號執行任意程式，可直接讀寫 `~/Library`、UserDefaults、`freq.db`、`commands.json`、skill copy，甚至用自己的 event tap 偷按鍵；這是 OS 使用者邊界，輸入法本身無法完全阻擋。`0700`／`0600` 只擋其他 local user，不阻擋同使用者。
- **密碼欄位**：Yabomish 預設在 `IsSecureEventInputEnabled` 為真時暫停且不記錄；若使用者開 `allowSecureInput` 或 host app 有 show-password 類 Secure Event Input 漏洞，輸入法仍會收到內容；本程式只保證不落 log／字頻，無法修補 host/OS bug。
- **`freq.db` 注入**：若同使用者寫入僞造字頻或 pinned 候選，可能讓候選順序變成攻擊者想要的字（填入錯誤）；目前沒有對 DB 做簽章/HMAC，權限已收緊，但同使用者仍可改。若要更高完整性可另加 DB 校驗或忽略異常更新頻率。
- **偏好／開關篡改**：`defaults write` 由同使用者可直接改任何偏好（包括 `allowSecureInput`、`aiBaseURL`、`aiCommand`）；`yabomishctl` 的 `--allow-risky` 只防 agent 誤操作，不防直接改 defaults。`yabomish-settings` skill 已限制不得自行加 `--allow-risky` 且不得改 `commands.json`。AI 請求現在只會把 Keychain key 送到對應端點（本輪已修 Keychain 帳號與 Base URL 不符時的憑證外送路徑）。
- **語料供應鏈**：manifest SHA-256 與 zip 白名單阻止下載內容篡改，但若 GitHub Release/Repo/簽章發佈權被入侵，便需要靠 GitHub 帳號安全、review 與離線雜湊核對。
- **CVE-2026-112426**：此機 macOS 27.3.1 已高於已修補版本；仍應保持系統更新，並驗證輸入法 bundle ID 與簽章 identifier 一致與 Developer ID。
- **IME 天生信任邊界**：任何 active input method 都可看到你打的字；不使用 Yabomish 時應切回系統輸入法。

## 驗證（本輪最後一次修改後）

- `./yabomish.sh test`：**1005 passed, 0 failed**（含 AI keyAccount 綁定、SHA-256、freq 抑制、shell 計數、全型模式與 deterministic property／fuzz 測試）；settings CLI 22 項 OK、skill workflow 7 項 OK
- `./tools/verify-lean.sh`：Lean 4 `YabomishSpec` 全部證明通過（`FullWidthInput`、`ClipboardDeliveryPolicy`、`authorizedKeyAccount` 的抽象模型）
- `python3 tools/test_skill_workflow.py -v`：7/7 OK；discoverability `registered=True`
- `./yabomish.sh build full`、`./yabomish.sh build nano`：成功
- `cd site && npm run build`：13 pages 成功（含更新後的 AI keyAccount 說明）
- `ruby tools/check-variant-matrix.rb`：38 rows、無漂移
- `python3 tools/gen_prefs_table.py --check`：90 鍵同步
- `bash -n yabomish.sh tools/release.sh`、`git diff --check`：通過
- 實際 `~/Library/Application Support/Yabomish` 已確認為 `drwx------`；`freq.db`／`freq.db-wal`／`commands.json`／`debug.log` 為 `0600`
- profile skill 為固定 copy，與 repo skill 內容一致（`diff -r` 無差異）

## 建議下一輪自動化

- 以 Windows/CI GUI host 實測密碼欄 + show-password toggles + `debugMode=true`
- CIN 文字／CINM binary fuzz 已加入 `testCINFuzzProperties`；仍待補 corpus binary parser fuzz 與 RSS／時間上限檢查
- 加 release 檢查：Hardened Runtime、notarization、stapler、entitlements 白名單
- 加 `freq.db` 異動偵測（SQLite integrity_check、異常 count 觸發提示）
- skill copy 同步檢查（repo skill hash 與 profile copy 不一致時提醒）
