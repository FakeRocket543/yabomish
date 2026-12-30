# 可選打字機與錯誤提示音（#71／#72）

日期：2026-12-30  
分支：`feat/sound-effects`  
版本：`0.5.15-beta-1`

## 範圍

- 實作 issue #71 的可選打字機按鍵音：預設關、音量、試聽、字母多 take 輪播、空白／退格／換行／行尾鈴區分。
- 實作 issue #72 的可選失敗提示音：只針對需要提醒的失敗，不含一般打字錯誤／未知命令；debounce、安全輸入與系統靜音靜音。
- 使用 CC0 開源素材，打包為 AAC-LC `.m4a`；附完整出處、授權與 SHA-256。
- 設定程式「介面」頁新增兩個獨立區塊；「說明」頁新增「音效」與「AI 助手與本機 skill」引導；同步文件、schema、skill、README、網站手冊與截圖。
- 依使用者要求將版本推至 `0.5.15-beta-1`；iTerm2 配色周邊只先開 issue #73，未在本分支實作。

## 音效素材與授權

13 個 AAC-LC、44.1 kHz、單聲道、96 kbps `.m4a`，合計 54,214 bytes（約 53 KB），位於
`YabomishIM/Resources/Sounds/`：

| 檔案 | 用途 | 來源（皆 CC0 錄音） |
|---|---|---|
| `key-01.m4a`…`key-08.m4a` | 字母敲擊（8 take 輪播） | BigSoundBank Typewriter #5（Hermes Precisa 305），Joseph SARDIN；SoundType 前處理 |
| `space.m4a` | 空白鍵 | BigSoundBank Typewriter, space（Hermes Precisa 305），Joseph SARDIN；SoundType 前處理 |
| `backspace.m4a`、`return.m4a` | 退格／換行 | Freesound 801118「Typewriter Typing, Bell and Roller」，nvmbky；SoundType 前處理 |
| `bell.m4a` | 行尾鈴 | BigSoundBank Typewriter, Bell #1，Joseph SARDIN |
| `error.m4a` | 需要提醒的失敗提示 | OpenGameArt「Error」，EZduzziteh |

- 詳細出處、處理步驟與 SHA-256：`docs/licenses/sounds.md`。
- App 內建：`YabomishIM/Resources/Sounds/ATTRIBUTION.md`、`SoundType-MIT.txt`；`About` 頁列出音效來源與 SoundType MIT；根目錄 `NOTICE` 同步。
- SoundType（<https://github.com/M3RCU3Y/SoundType>）以 MIT 釋出，CC0 原錄音的單鍵切段由該專案提供；MIT 全文已附於 repo 與 app bundle。

## 實作

### 音效政策與播放

- `YabomishIM/Sources/Shared/SoundEffectPolicy.swift`
  - `SoundTriggerPolicy`：只將文字鍵、空白、退格、換行對應到事件；方向鍵、Tab、Esc、修飾鍵、功能鍵與媒體鍵不響。
  - `SoundEffectPolicy.shouldPlayTypewriter`：關閉／安全輸入／key repeat 一律不播。
  - `ErrorSoundDebounce`：同一錯誤 0.9 秒內不重複。
  - `TypewriterRoundRobin`：8 個 take 洗牌輪播，不連續重複。
  - `TypewriterLineTracker`：行內欄位計數（字母／空白 +1、退格 −1、換行歸零、滿 60 響一次鈴），模擬行尾鈴。
  - 常數 asset 名稱表只建一次，避免按鍵熱路徑配置。
- `YabomishIM/Sources/SoundEffectPlayer.swift`
  - `AVAudioPlayer` 懶載入、快取；缺檔／解碼失敗靜默忽略，不影響輸入。
  - `enableRate` 在 `prepareToPlay()` 前設定（避免 rate 被忽略）；字母音音量與速度各 ±3% 微隨機。
  - 安全輸入以 `IsSecureEventInputEnabled()` 雙重擋（controller 與 player）。
  - 音量與輸出跟隨系統音量／靜音；關閉時不建立或解碼 `AVAudioPlayer`。
- `YabomishIM/Sources/YabomishInputController.swift`
  - `handle(_:)` 在非安全 keyDown 且無 Cmd／Control／Option 時播放；自動重複跳過。
  - `deactivateServer` 重置行尾鈴欄位。
  - `engineDidShowErrorToast` 顯示 HUD 文字並播放錯誤提示音。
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
- `SoundPreviewPlayer.swift`：試聽播放器；打字機示範依序播放兩次敲擊、空白、退格、換行、鈴；錯誤音單次播放。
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
- 統一音效文字：按鍵落下即播（含組字碼／選字鍵）、字母 8 take ±3%、行尾鈴為每行欄位 60（退格減一、換行歸零）、錯誤音實際觸發範圍與安全輸入／debounce 條件。
- 新增管理程式內「AI 助手與本機 skill」引導與搜尋項目；README／docs/usage／網站手冊補上如何用 `omp --skill=skills/yabomish-settings`（或安裝到 agent skills 目錄）與 `tools/yabomishctl.py` 請 agent 開關功能，並註明 CLI／skill 在 repo、不隨 App 安裝包打包。

## Subagent 與自我審查

- **SoundEffectsReview**（reviewer）：報告 6 項，全部修正：
  1. `AVAudioPlayer.enableRate` 必須在 `prepareToPlay()` 前設定 → 已在 `player(named:)` 先啟用 key rate。
  2. shell 一鍵指令非零退出未報告 → `_runShellAsync` 改 `reportExit: true`。
  3. Freesound 801118 曲名誤寫 → 更正為 “Typewriter Typing, Bell and Roller”。
  4. 文件誤稱「注音／倉頡每字聲音」 → 全部移除，改為實際 keyDown 說明。
  5. `assetNames` 每鍵配置 → 改為 static 常數表；補上數字鍵盤 `=` 與舊款 PowerBook keypad Enter。
  6. 隨機範圍與文件不符 → 實作與文件統一為 ±3%。
- **SoundDocsAudit**（scout）：發現的 P1／P2 已處理：
  - 錯誤音範圍：移除未知翻譯目標與空 preset 的清單音效；文件改為實際觸發範圍（翻譯／OCR、`,,V` 系列剪貼簿、`,,AI`／一鍵指令、`commands.json` 自訂指令）。
  - 行尾鈴、keyDown 範圍、關閉音訊描述、SoundType MIT bundling、About／NOTICE／README／網站資料來源／skill UI 路徑、schema 90 鍵、release Prefs 音效驗證、`test_yabomishctl` 鍵數等全數修正與重整。
- 介面截圖中的色差是既有三層材質（側欄 `.ultraThinMaterial`／內容背景／卡片 `.regularMaterial`），非本分支造成；截圖已更新但未改動既有材質設計。

## 驗證

| 檢查 | 結果 |
|---|---|
| `./yabomish.sh test` | **951 passed, 0 failed**；CLI 22 tests OK；skill workflow 6 tests OK |
| `bash YabomishIM/Tests/run_panel_e2e.sh` | **33 passed, 2 failed**（既有面板幾何 assertion：`fixedOverride=false` 與 global cursor；非本次音效改動；本環境偶發，先前同版本曾 35/0） |
| `./yabomish.sh build full` | 成功：`20261230.2234.928fa64`（110 MB） |
| `./yabomish.sh build nano` | 成功：`20261230.2236.928fa64`（2.4 MB） |
| `cd site && npm run build` | 成功，13 pages |
| `python3 tools/gen_prefs_table.py --check` | 通過，90 鍵 |
| `ruby tools/check-variant-matrix.rb` | 38 rows，無漂移 |
| `bash -n yabomish.sh tools/release.sh`、`git diff --check` | 通過 |
| AAC 素材 | 13/13 檔 `aac,LC,44100,1ch`；`testSoundAssets` 以 `AVAudioPlayer` 解碼通過 |
| 視覺驗收 | 實機 0.5.15 build 設定程式「介面」頁截圖確認；見 `docs/images/prefs-appearance.webp` |

## 已知限制

- 打字機音效跟隨實體 keyDown（不是 commit）；嘸蝦米組字每字 2–4 碼，因此每碼一聲。選字數字鍵與 `,,` 指令字元也會響；不喜歡可關閉。
- 行尾鈴以每行 60 個字母／空白欄位近似，並非實際 app 排版量測；切 app／換行／退格會更新欄位計數。
- 尚未做人工聽感驗收（音效以 CC0 實錄素材、AAC 解碼與 UI 試聽按鈕確認）；可按「試聽」由使用者確認喜歡的音量與音色。
- 本機 skill 與 `tools/yabomishctl.py` 位於 repo，不隨 DMG/App 打包；只有安裝版時需 clone repo 才能用 agent CLI 流程。
- iTerm2 配色周邊（#73）只開 issue 調研，未在本分支實作。
