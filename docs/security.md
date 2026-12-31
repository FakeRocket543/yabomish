# 安全性與隱私

更新：2026-12-31  
完整稽核與攻擊面研究：`docs/audits/20261231-ime-security-tests.md`

## 安全邊界摘要

- 打字、查碼、繁簡轉換、系統翻譯與圖片 OCR 預設在本機處理。
- 網路只用於：首次下載聯想語料（HTTPS + SHA-256）、使用 AI 功能時送到設定的端點，以及設定程式 AI 分頁查詢 models.dev 公開模型目錄。
- `commands.json` 的 `shell`／`open`／`hermes` 是設計上的本機指令出口，只在使用者設定並輸入對應 `,,` 快捷碼時執行。
- 安裝器需要管理員權限；輸入法本體以一般使用者權限執行，不使用 Touch ID／`LocalAuthentication`／`sudo`。

## 本輪修復與補強

- 語料下載解壓改為檔名白名單；拒絕 `commands.json`、`ai-endpoints.json`、snippets、Plugins、路徑穿越與 symlink。
- CIN 匯入統一限制 100 MB／500,000 行；CIN 只當資料解析，不執行內容。
- Application Support 目錄收緊為 `0700`，`freq.db`、`commands.json`、`ai-endpoints.json`、`user_snippets.json`、`liu.cin`／`liu.bin`、`debug.log` 收緊為 `0600`。
- AI Keychain 帳號與 Base URL 綁定：`endpoint/<名稱>` 只能用於該端點的 URL，`default` 只能用於全域 Base URL；拒絕任意帳號名稱，避免 settings 檔被改寫後把 API key 外送。
- 語料下載的 SHA-256 比對抽出 `DataDownloader.hashMatches` 並補上相符／不符／檔案缺失回歸測試；實際下載仍先驗 SHA-256，再進 staging 與白名單解壓。
- `,,RL` 重載後若載入的 `commands.json` 含 shell 條目，會以提示回報數量與「輸入對應快捷碼才會執行」；有無效條目被略過時也會提示。
- 設定包匯入若含 shell 指令，寫入前以系統對話框列出數量並要求確認。
- `yabomish-settings` skill 改為固定版本 copy，限制不得自行 `--allow-risky`、不得改寫設定檔或執行網路／shell。

## 測試覆蓋

| 風險面 | 自動化測試 | 實測探針／審查 | 尚未自動化的部分 |
|---|---|---|---|
| 密碼欄位與安全輸入 | `SoundEffectPolicy` 安全輸入靜音；`FreqTracker.suppressRecording` 阻擋字頻、bigram、查字歷史、pin（`testSecuritySuppressedFrequencyRecording`） | 隔離 `DebugLog` 探針：`muted=true` 時 `bytes=0`，信用卡樣本未落地；controller 在 `IsSecureEventInputEnabled()` 時預設回傳不處理、設 `DebugLog.muted` 與 `freqTracker.suppressRecording`；AFM 進場與完成皆有 secure input 閘 | 未在預設 suite 自動化「真實 macOS 密碼欄 + AFM 不觸發」的 GUI 端到端；屬手動／實機驗收 |
| `commands.json` shell 指令 | `testSecurityReloadShellCommandCount`（含殘缺 shell 條目計數）；`AIConfigValidation.shellEntryCount`；`buildCLIArgv` 不重複代換測試；匯入對話框與 `,,RL` 提示程式碼 | shell 以 `/bin/zsh -c` 於使用者權限執行，5 秒 SIGTERM、再加 1 秒 SIGKILL；shell 腳本不插入 `{clip}`／`{prompt}`，這兩者只走 CLI argv 樣板 | 沒有讓使用者逐條確認每次 shell 執行的 UI；沒有 sandbox；同使用者直接改寫 `commands.json` 仍可繞過匯入提示 |
| 剪貼簿 | `ClipboardDeliveryPolicy`：200 字上限、1 秒延遲、剪貼簿變更、焦點變更、組字中、選取變更；`ClipboardProcessor` 圖片／文字優先與 OCR 測試 | 自動貼上後 0.55 秒只在 `changeCount` 仍等於本次寫入值時還原原剪貼簿；期間剪貼簿被改則保留新內容 | 0.55 秒還原與合成 Cmd+V 的實際 OS 時序未納入預設自動化 GUI 測試 |
| AI 端點與 API key | `testSecurityAIKeyAccountBinding`（endpoint／default 相符與不符、任意帳號拒絕）；匯出設定包移除明文 `apiKey`；`buildCLIArgv` 佔位符不重複展開；`testSecurityReloadShellCommandCount` 周邊驗證 | `ai-endpoints.json` 只寫 `keyAccount`，金鑰由 `AIKeychain` 寫 Keychain；`runAIHTTP` 只送往設定 Base URL；`models.dev/api.json` 是無 body／無金鑰的公開型錄請求；閒置 IM 無對外 socket | 未以封包擷取器做自動化端到端；`commands.json` 內手寫明文 `apiKey` 仍相容讀取；第三方端點／本機 agent 的隱私取決於該服務 |
| 語料下載與完整性 | `testSecurityCorpusZipAllowlist`（惡意／合法 zip）；`testSecurityCorpusSHA256Verification`（相符、不符、檔案缺失）；`testCINFuzzProperties`（CIN 文字與畸形 CINM 二進位 fuzz）；CIN 注入與上限測試 | `corpus_manifest.json` 目前有 pinned SHA-256；解壓先 staging、驗證 marker 後才搬入；HTTP 非 2xx、SHA 不符都中止且刪除下載檔 | manifest 缺失、空值或預留 `UPDATE_THIS_HASH_ON_RELEASE` 時仍會略過 SHA 檢查（目前資源已填正式值）；corpus binary parser 尚未做獨立 fuzz harness |

## 已知風險與目前處置

1. **同一使用者本機惡意程式**：可直接改 `defaults`、`commands.json`、`freq.db` 或執行 event tap。`0700`／`0600` 只防其他本機帳號，不防同使用者；`freq.db` 目前沒有 HMAC／簽章，偽造字頻可影響候選排序。
2. **shell 指令本質上是本機執行能力**：風險鍵與匯入提示只能降低誤匯入；使用者若直接覆寫 `commands.json` 或確認惡意設定包，之後輸入對應快捷碼仍會以使用者權限執行 shell。沒有每命令二次確認或沙盒。
3. **密碼欄位依賴 host／OS 的 Secure Event Input**：使用者開啟 `allowSecureInput`，或 host app 有 show-password／secure input 狀態漏洞時，輸入法仍可能收到按鍵；本程式保證的是安全期間不寫 log／不學字頻／不觸發 AFM，無法修補 host app。
4. **debugMode 會記錄輸入文字**：包含部分 commit、AFM 語境與 prompt 前段；檔案雖為 `0600` 且安全輸入期間靜音，仍建議只在除錯時開啟。
5. **AI 與本機 agent 的信任邊界**：prompt 與 `{clip}` 會送到使用者選擇的服務；本機 agent 若被設定成有工具權限，prompt injection 可在其權限範圍內操作。模型輸出本身不會被 `eval`，也不會直接成為 shell 指令；AFM 僅產生候選建議。
6. **語料供應鏈**：若 GitHub Release／repo 發佈權被入侵，或 manifest 被改為空／預留 SHA，白名單與 SHA 檢查可能被繞過或失去完整性保護；發佈流程需保護帳號並核對離線雜湊。
7. **OS／輸入法信任邊界**：active input method 本來就能看到輸入文字；CVE-2026-112426 等 OS 層漏洞需靠 macOS 更新，不能只靠輸入法修補。

## 重現驗證

```shell
./yabomish.sh test
./tools/verify-lean.sh
python3 tools/test_skill_workflow.py -v
ruby tools/check-variant-matrix.rb
python3 tools/gen_prefs_table.py --check
```

安全相關測試集中於 `YabomishIM/Tests/test_security.swift`、`YabomishIM/Tests/test_properties.swift`、`YabomishIM/Tests/main.swift` 與 `tools/test_skill_workflow.py`。

## Lean 4 純邏輯規格（非整機驗證）

`verification/lean/YabomishSpec.lean` 以 Lean 4 模型驗證三個純規則：

- `FullWidthInput`：ASCII 數字／字母全型映射的範圍、大小寫與非目標字元不變
- `ClipboardDeliveryPolicy.decide`：自動貼上 iff 全部安全條件成立、剪貼簿變更優先
- `CommaCommandRunner.authorizedKeyAccount`：`default` 只在目標等於全域 URL 時通過、`endpoint/<name>` 只在該端點 URL 相符時通過、任意帳號永不通過

執行：`./tools/verify-lean.sh`（需要 Lean 4／Lake；非 `./yabomish.sh test` 的執行期依賴）。模型假設 URL 已正規化，且**不證明** Swift binary、AppKit／InputMethodKit、Keychain、SQLite、檔案系統或 OS 行為；Swift 端的 `test_properties.swift` 負責差分／property／fuzz 對齊。
