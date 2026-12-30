# 可選打字機與錯誤提示音（#71／#72）

日期：2026-12-30  
分支：`feat/sound-effects`  
版本：`0.5.16`（正式版候選）

## 範圍

- 實作 issue #71 的可選打字機按鍵音：預設關、音量、試聽、字母與數字固定鍵音、獨立標點短音、空白／退格／換行區分；後續依使用者回饋移除隨機輪播與 60 鍵行尾鈴，改為同鍵固定音色，並以預載 `AVAudioEngine` 降低按鍵延遲。
- 實作 issue #72 的可選失敗提示音：只針對需要提醒的失敗，不含一般打字錯誤／未知命令；debounce、安全輸入與系統靜音靜音。
- 使用 CC0 開源素材，打包為 AAC-LC `.m4a`；附完整出處、授權與 SHA-256。
- 設定程式「介面」頁新增兩個獨立區塊；「說明」頁新增「音效」與「AI 助手與本機 skill」引導；同步文件、schema、skill、README、網站手冊與截圖。
- 依使用者要求將本版定為 `0.5.16`（偶數版、正式版候選）；iTerm2 配色周邊只先開 issue #73，未在本分支實作。

## 音效素材與授權

13 個 AAC-LC、44.1 kHz、單聲道、96 kbps `.m4a`，合計 40,035 bytes（約 39 KB），位於
`YabomishIM/Resources/Sounds/`：

| 檔案 | 用途 | 來源（皆 CC0 錄音） |
|---|---|---|
| `key-01.m4a`…`key-08.m4a` | 字母／數字（8 個固定取樣，依 keyCode 固定對應） | BigSoundBank Typewriter #5（Hermes Precisa 305），Joseph SARDIN；SoundType 前處理 |
| `punctuation.m4a` | 標點／符號（固定升調 300 cents、裁切 0.11 秒） | BigSoundBank Typewriter #5（Hermes Precisa 305）`key-09.wav`，Joseph SARDIN；SoundType 前處理 |
| `space.m4a` | 空白鍵 | BigSoundBank Typewriter, space（Hermes Precisa 305），Joseph SARDIN；SoundType 前處理 |
| `backspace.m4a` | 退格 | Freesound 801118「Typewriter Typing, Bell and Roller」，nvmbky；SoundType 前處理 |
| `return.m4a` | 換行（裁切 0.18 秒） | Chosic Typewriter Desk（54458），Sound Effects / Chosic；SoundType 前處理 |
| `error.m4a` | 需要提醒的失敗提示 | OpenGameArt「Error」，EZduzziteh |

- 詳細出處、處理步驟與 SHA-256：`docs/licenses/sounds.md`。
- App 內建：`YabomishIM/Resources/Sounds/ATTRIBUTION.md`、`SoundType-MIT.txt`；`About` 頁列出音效來源與 SoundType MIT；根目錄 `NOTICE` 同步。
- SoundType（<https://github.com/M3RCU3Y/SoundType>）以 MIT 釋出，CC0 原錄音的單鍵切段由該專案提供；MIT 全文已附於 repo 與 app bundle。

## 實作

### 音效政策與播放

- `YabomishIM/Sources/Shared/SoundEffectPolicy.swift`
  - `SoundTriggerPolicy`：將字母／數字、標點與符號、空白、退格、換行分類；方向鍵、Tab、Esc、修飾鍵、功能鍵與媒體鍵不響。
  - `SoundEffectPolicy.shouldPlayTypewriter`：關閉／安全輸入／key repeat 一律不播。
  - `ErrorSoundDebounce`：同一錯誤 0.9 秒內不重複。
  - `TypewriterKeyProfile`：字母／數字同一 keyCode 固定對應同一 take 與同一 ±3% 固定播放速度，不輪播、不隨機；標準鍵盤 0–103 內 profile 唯一。標點／符號使用獨立 `punctuation.m4a` 短音。
  - 常數 asset 名稱表只建一次，避免按鍵熱路徑配置。
- `YabomishIM/Sources/SoundEffectPlayer.swift`
  - 改以預載 `AVAudioEngine` + 8 個 `AVAudioPlayerNode` × `AVAudioUnitVarispeed` voice 播放；AAC 檔以 `AVAudioFile` 解成 PCM buffer，按鍵路徑只 `scheduleBuffer`，不做檔案解碼或 `AVAudioPlayer.play()`。
  - `refreshEnabledState()`／`prepareIfEnabled()` 在背景建立 graph、啟動引擎與預熱 voices；AppDelegate／`activateServer` 於偏好變更或啟用時呼叫；尚未預載完成時跳過播放，不阻塞按鍵；停用音效時關閉引擎。
  - `preload()` 同步路徑供測試與預檢；缺檔／解碼失敗靜默忽略，不影響輸入。
  - 安全輸入以 `IsSecureEventInputEnabled()` 雙重擋（controller 與 player）；音量與輸出跟隨系統音量／靜音。
- `YabomishIM/Sources/YabomishInputController.swift`
  - `handle(_:)` 先處理輸入事件（`handleWithNewEngine`），再播放打字音，避免音效工作影響文字輸出；自動重複跳過。
  - `engineDidShowErrorToast` 顯示 HUD 文字並播放錯誤提示音。
  - `AppDelegate` 啟動與 prefsChanged 時通知播放器背景預載。
- 錯誤提示音觸發：
  - `ClipboardActionCoordinators.swift`：翻譯／OCR 的驗證、runtime、無文字／無圖片、辨識失敗等（安全輸入錯誤不響）。
  - `LLMCommandCoordinator.swift`：`,,AI`／preset 執行失敗（空 preset 選單與未知命令不響）。
  - `CommaCommandDispatcher.swift`：`,,V` 系列剪貼簿無文字／無圖片、未知翻譯目標不響；`,,TR` family 走 coordinator。
  - `CommaCommandRunner.swift`：自訂 `open`／`shell`／`hermes` 失敗（shell 亦回報非零退出）走 error callback。
- 設定鍵（4 個；schema 86 → 90 鍵）：
  - `typewriterSoundEnabled`（Bool，預設 `false`）
  - `typewriterSoundVolume`（Double 0–1，預設 `0.7`）
  - `errorSoundEnabled`（Bool，預設 `false`）
  - `errorSoundVolume`（Double 0–1，預設 `0.7`）

### 設定程式 UI

- `YabomishPrefs/Sources/InterfaceTab.swift`：新增「打字機音效」「錯誤提示音」兩個 `SettingsSection`；開啟後顯示音量滑桿（0–100%）與「試聽」按鈕；關閉時不初始化音訊播放器。
- `SoundPreviewPlayer.swift`：試聽播放器；打字機示範依序播放兩次敲擊、空白、退格、換行；錯誤音單次播放。
- `ContentView.swift`：搜尋索引新增「打字機音效」「錯誤提示音」。
- `HelpTab.swift`：新增無條件「音效」與「AI 助手與本機 skill」guide，nano 也可見；後者說明 `skills/yabomish-settings/SKILL.md`、`omp --skill=...`、其他 agent 載入方式、agent 使用範例與 `tools/yabomishctl.py` CLI。
- `AboutTab.swift`：授權區新增音效來源與 SoundType MIT。
- 截圖：更新 `docs/images/prefs-appearance.webp`（同步 `images/`、`site/public/images/`）；實機確認兩個聲音區塊、滑桿、試聽按鈕、除錯區塊無截斷或重疊。

### 建置與打包

- `yabomish.sh`、`tools/release.sh`：IM 與 Prefs 都複製 `Resources/Sounds`；連結 AVFoundation／Carbon；Prefs 編譯 `SoundEffectPolicy.swift`；release 驗證 IM 與 Prefs 音效檔存在。
- `run_tests.sh`／`run_panel_e2e.sh`：加入 AVFoundation／Carbon 連結。
- `tools/gen_prefs_table.py`：加入 4 個音效鍵與描述；重生 `docs/settings-schema.json`、`docs/settings-reference.md`（90 鍵）。
- `tools/test_yabomishctl.py`（90 鍵）、`tools/test_skill_workflow.py`（90 鍵）同步。

### 文件與 skill

- 更新：`README.md`、`docs/usage.md`、`YabomishPrefs/Resources/help.md`、`site/src/content/chapters/07/08/09/10`、`skills/yabomish-settings/SKILL.md`、`CHANGELOG.md`、`NOTICE`。
- 統一音效文字：按鍵落下即播（含組字碼／選字鍵）、字母／數字固定音色、標點獨立短音、空白／退格／換行獨立（換行改用 Chosic 取樣）、不計數／不播行尾鈴、低延遲引擎與高速打字者關閉建議、錯誤音實際觸發範圍與安全輸入／debounce 條件。
- 新增管理程式內「AI 助手與本機 skill」引導與搜尋項目；README／docs/usage／網站手冊補上如何用 `omp --skill=skills/yabomish-settings`（或安裝到 agent skills 目錄）與 `tools/yabomishctl.py` 請 agent 開關功能，並註明 CLI／skill 在 repo、不隨 App 安裝包打包。
- 追加依使用者回饋的修正：標點獨立短音（Hermes `key-09` 升調裁切）、換行改用 Chosic Typewriter Desk 取樣、移除 60 鍵行尾鈴、同鍵固定音色；並以預載 `AVAudioEngine` 取代每次 `AVAudioPlayer.play()` 的阻塞路徑。

## Subagent 與自我審查

- **SoundEffectsReview**（reviewer）：報告 6 項，全部修正：
  1. `AVAudioPlayer.enableRate` 必須在 `prepareToPlay()` 前設定 → 當時已修正；後續依效能測試改為 `AVAudioEngine` 預載播放。
  2. shell 一鍵指令非零退出未報告 → `_runShellAsync` 改 `reportExit: true`。
  3. Freesound 801118 曲名誤寫 → 更正為 “Typewriter Typing, Bell and Roller”。
  4. 文件誤稱「注音／倉頡每字聲音」 → 全部移除，改為實際 keyDown 說明。
  5. `assetNames` 每鍵配置 → 改為 static 常數表；補上數字鍵盤 `=` 與舊款 PowerBook keypad Enter。
  6. 隨機範圍與文件不符 → 當時統一為 ±3%；後依使用者回饋全面改為固定 keyCode profile，不再隨機。
- **SoundDocsAudit**（scout）：發現的 P1／P2 已處理：
  - 錯誤音範圍：移除未知翻譯目標與空 preset 的清單音效；文件改為實際觸發範圍（翻譯／OCR、`,,V` 系列剪貼簿、`,,AI`／一鍵指令、`commands.json` 自訂指令）。
  - keyDown 範圍、關閉音訊描述、SoundType MIT bundling、About／NOTICE／README／網站資料來源／skill UI 路徑、schema 90 鍵、release Prefs 音效驗證、`test_yabomishctl` 鍵數等全數修正與重整。
- 介面截圖中的色差是既有三層材質（側欄 `.ultraThinMaterial`／內容背景／卡片 `.regularMaterial`），非本分支造成；截圖已更新但未改動既有材質設計。

## 驗證

| 檢查 | 結果 |
|---|---|
| `./yabomish.sh test` | **951 passed, 0 failed**；CLI 22 tests OK；skill workflow 6 tests OK |
| `bash YabomishIM/Tests/run_panel_e2e.sh` | **33 passed, 2 failed**（既有面板幾何 assertion：`fixedOverride=false` 與 global cursor；非本次音效改動；本環境偶發，先前同版本曾 35/0） |
| `./yabomish.sh build full` | 成功（加入獨立標點／AVAudioEngine 後重跑） |
| `./yabomish.sh build nano` | 成功（加入獨立標點／AVAudioEngine 後重跑） |
| `cd site && npm run build` | 成功，13 pages |
| `python3 tools/gen_prefs_table.py --check` | 通過，90 鍵 |
| `ruby tools/check-variant-matrix.rb` | 38 rows，無漂移 |
| `bash -n yabomish.sh tools/release.sh`、`git diff --check` | 通過 |
| AAC 素材 | 13/13 檔 `aac,LC,44100,1ch`；`testSoundAssets` 以 `SoundEffectPlayer.preload()` 解碼並啟動音訊引擎通過 |
| 效能實測 | 新 `AVAudioEngine` player（80 keys、50 ms 間隔）：預載 121.0 ms 一次；按鍵呼叫平均 **0.064 ms**、最大 0.592 ms；播放期間 CPU 121.6 ms／4.32 s（**2.81% 單核**）；預載後閒置 2.01 s 仍佔 50.9 ms（**2.54% 單核**，停用後釋放）。舊 `AVAudioPlayer` 路徑：呼叫平均 2.57 ms、最大 97.70 ms（主執行緒阻塞風險）。 |
| 視覺驗收 | 實機 0.5.16 build 設定程式「介面」頁截圖確認；見 `docs/images/prefs-appearance.webp` |

## 0.5.16 候選封裝

- DMG：`Yabomish-0.5.16.dmg`（5,691,813 bytes，SHA-256 `6b14d684a8d32575cbae636f7d1201c9eb87b64a8f712bf12b78b15de8231db8`）
- Notarization：submission `a5ca4268-5579-497e-8c9e-5e2e040c1f92` → **Accepted / Ready for distribution**；`xcrun stapler validate` 通過
- `spctl --assess`：安裝器、`YabomishIM.app`、`YabomishPrefs.app` 皆 `accepted / Notarized Developer ID`（Developer ID Application: CHIH HSIAN LIN, 2SYA986D7H）
- 內含版本：`0.5.16`／build `0.5.16.20261230.2349.99aafae`；universal `x86_64 arm64`
- 兩個 App bundle 的 `Contents/Resources/Sounds/` 皆含 13 個 AAC、`ATTRIBUTION.md`、`SoundType-MIT.txt`
- 候選測試期間 `corpus_manifest.json` 維持指向已存在 Release 的 `0.5.9-beta` 語料包；正式 release 前依 SOP 重產 manifest 與語料 zip，避免試用版首次下載 404

## 已知限制

- 打字機音效跟隨實體 keyDown（不是 commit）；嘸蝦米組字每字 2–4 碼，因此每碼一聲。選字數字鍵與 `,,` 指令字元也會響；不喜歡可關閉。
- 字母／數字以 8 個取樣與 13 段固定 ±3% 速度建立唯一固定 profile：同鍵每次都相同，不同鍵有固定細微差異；標點有獨立短音；不再用打字次數計數或播放行尾鈴。
- 音效引擎啟動（約 121 ms）與 PCM 解碼只在背景預載一次；啟用期間引擎常駐（閒置約 2.5%、打字時約 2.8% 單核 CPU；停用時呼叫 `shutdown()` 關閉），並受藍牙／外接音訊裝置輸出延遲影響。音效是附加回饋，高速打字者或追求最低延遲者建議關閉。
- 尚未做人工聽感驗收（音效以 CC0 實錄素材、AAC 解碼、預載與 UI 試聽按鈕確認）；可按「試聽」由使用者確認喜歡的音量與音色。
- 本機 skill 與 `tools/yabomishctl.py` 位於 repo，不隨 DMG/App 打包；只有安裝版時需 clone repo 才能用 agent CLI 流程。
- iTerm2 配色周邊（#73）只開 issue 調研，未在本分支實作。
- 全鍵盤獨立音效查證（2026-12-30）：免費 CC0 路徑目前沒有 26 字母各一檔；Keyslam typewriter packs 是 Selectric 20 takes／Olivetti 25 takes（從單一錄音切段，非逐字母）。商業 Epic Stock Media／Khron Studio `Typewriters Memories`（1008 files、4 台機器、明確包含 each letter 獨立鍵擊）存在，但為付費 royalty-free、192 kHz/24-bit 約 6GB，且需確認可重散布於 App 的授權；本版未採用。
- 版權標示：`docs/licenses/sounds.md`（來源、作者、CC0／SoundType MIT、處理、SHA-256）、`YabomishIM/Resources/Sounds/ATTRIBUTION.md`、`SoundType-MIT.txt`（repo 與 App bundle）、根目錄 `NOTICE`、關於頁與 README／網站手冊均已載明。
