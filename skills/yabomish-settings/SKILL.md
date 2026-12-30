---
name: yabomish-settings
description: Help configure or troubleshoot the Yabomish macOS input method (嘸蝦米/無蝦米 with English next-word) via its UserDefaults keys. Use when asked to change a Yabomish setting, diagnose why a setting "didn't apply", or debug the input mode label / candidate panel / corpus download.
---

# Yabomish 設定協助

適用版本：**≥ 0.5.7-beta.2**（`tools/yabomishctl.py`／`docs/settings-schema.json` 隨此版加入；0.5.10 起新增翻譯／聯想秒數鍵，0.5.16 起 schema 為 90 鍵，再加入四個可選音效鍵 `typewriterSoundEnabled`／`typewriterSoundVolume`／`errorSoundEnabled`／`errorSoundVolume`）。更舊的安裝沒有 `composingCodeCase`（beta.3 起）、`showActivateToast` 的模式提示統一閘門語意（beta.3 起；更早只控制切入提示）、`englishNextWord` / `englishPanelMode` / `inputModePolicy=global`（beta.1 起）、0.5.10 的翻譯／聯想秒數鍵，以及 0.5.16 的音效鍵——先確認使用者版本再套表。

載入方式：此 skill 位於 repo `skills/yabomish-settings/SKILL.md`；omp 不會自動掃描 repo 的 `skills/`，需以 `omp --skill=skills/yabomish-settings` 載入，或把此目錄複製／連結到 agent 的 skills 目錄。

## 先讀 schema，再用 `tools/yabomishctl.py`

**正常操作一律走 CLI，不要手拼 `defaults write`**（從 repo 根目錄執行）：

```bash
python3 tools/yabomishctl.py schema --json                 # 全部鍵：型別／預設／允許值／範圍／依賴／敏感風險
python3 tools/yabomishctl.py get --suite dev --json        # 讀有效值（預設合併；aiAPIKey 顯示 [REDACTED]）
python3 tools/yabomishctl.py validate panelPosition=fixed # 只驗證，不寫
python3 tools/yabomishctl.py set panelPosition fixed --dry-run
python3 tools/yabomishctl.py set panelPosition fixed --suite dev
python3 tools/yabomishctl.py apply --from settings.json --dry-run
python3 tools/yabomishctl.py profile list                  # 6 組情境模版
python3 tools/yabomishctl.py profile show speed-typing
python3 tools/yabomishctl.py profile apply speed-typing --suite dev --dry-run
python3 tools/yabomishctl.py backup --out before.json      # 不含敏感鍵
python3 tools/yabomishctl.py restore before.json --dry-run
```

安全規則：

- 只接受 schema 已知、可寫入的鍵；型別／enum／範圍／#RRGGBB／JSON 物件格式全部先驗證，批次 `apply` 全好才寫。
- 寫入為整 domain 更新（`defaults import` + 精確刪除非目標鍵），失敗會 rollback；成功後自動發 `com.yabomish.prefsChanged`（`--dry-run` 不寫不發）。
- **`aiAPIKey` 是敏感鍵（唯讀）**：由設定程式管理 Keychain；`get` 只顯示 `[REDACTED]` 與 presence、`backup` 不匯出、模版不含、CLI 不寫入（要改 key 請用設定程式的 AI 分頁）。
- **風險鍵**（`aiCommand`、`aiBaseURL`、`syncFolder`、`currentContext`、`allowSecureInput`）寫入／刪除需加 `--allow-risky`；CLI 只寫設定，**不會**執行 `aiCommand` 或 `commands.json` 的 shell 條目。`backup` 會包含已設定的風險鍵與已知動態鍵（`domain_*`、`appModeMemory`、`globalEnglishMode`、`downloadedCorpusVariant`；永不包含 `aiAPIKey`）；若備份中的風險鍵需要還原／刪除，`restore` 也要加 `--allow-risky`。
- `restore` 會沿用備份記錄的 suite/domain；跨 suite 還原需加 `--force-suite`（避免 dev 備份誤蓋 stable）。
- 預設 suite 是 `stable`；使用者說是 dev／nano 時務必加 `--suite dev`／`--suite nano`。`--domain` 僅供測試／進階覆寫。
- `--json` 給機器讀；`--dry-run` 先看 diff（`+` 新增、`~` 改值、`-` unset）。
- 鍵值 `null` 代表刪除以回預設（例：`set modeIndicatorStyle null`）。
- **安全邊界**：不得自行加 `--allow-risky`；若使用者要求改風險鍵，必須先說明風險並取得明確同意。此 skill 只用 `yabomishctl.py` 管理偏好，不得改寫 `commands.json`、`ai-endpoints.json`、Plugins、skill 檔或執行任何網路下載／shell 腳本。`debugMode=true` 會把輸入文字寫入 `debug.log`（安全輸入期間除外），除錯完畢應關閉並清除日誌。

### 三件事沒搞對，改了一定沒效

| variant | bundle id = suite (defaults domain) | 資料目錄 |
|---|---|---|
| stable | `com.yabomishim.inputmethod.YabomishIM` | `~/Library/Application Support/Yabomish/` |
| dev | `com.yabomishim.inputmethod.YabomishIMDev` | `~/Library/Application Support/YabomishDev/` |
| nano | `com.yabomishim.inputmethod.YabomishIMNano` | `~/Library/Application Support/YabomishNano/` |

**改錯 domain 是最常見的錯**：使用者說「我在用 dev 版」就要 `--suite dev`，不是 stable。

IM 的快照（`YabomishPrefs._snapshot`）只在 `refreshSnapshot()` 時重讀；GUI 與 `yabomishctl` 會自動通知，**手動 `defaults write` 不會**。若不得已手動改，請補發真正的分散式通知（以下 JXA 寫法可用；舊版 AppleScript 範例會 syntax error）：

```bash
osascript -l JavaScript -e 'ObjC.import("Foundation"); $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfo("com.yabomish.prefsChanged", $(), $());'
# 或重啟 IM（系統在下次切換輸入法時重啟）
killall YabomishIM
```

> 驗證：改完讀 `~/Library/Application Support/<資料目錄>/debug.log`
> （需 `debugMode=1`）看有沒有 `refreshSnapshot` 之後的行為變化。

### 鍵表別手寫，查生成的 schema／參考

`tools/gen_prefs_table.py` 從 `Prefs.swift` 的 `loadSnapshot()` 與
`PrefsStore.swift` 的 `forKey:` 字面值同時產生：

- `docs/settings-schema.json`：機器可讀 schema（90 鍵，含 allowed／min-max／pattern／depends_on／variants／sensitive／risky，及 6 組 profiles）；`yabomishctl.py` 直接讀這份
- `docs/settings-reference.md`：人類表格（含型別、預設、允許值／範圍與說明）

```bash
python3 tools/gen_prefs_table.py           # 重生兩份
python3 tools/gen_prefs_table.py --check   # CI/發版前確認沒 drift
```

**不要憑記憶猜鍵名**——`forKey` 字面值與 Swift 屬性名不一定同名
（例如 `pendingInputMode` 沒有同名屬性）。`domain_*`（專業詞庫開關）是動態鍵，不在固定 schema 清單；用設定程式或 ContextProfile 管理。`modeIndicatorX`／`modeIndicatorY` 是選配座標鍵，已列入 schema。

### 情境模版（`profile`）

| 名稱 | 用途 | 主要鍵 |
|---|---|---|
| `writing` | 文書／編輯：方向鍵不搶游標、關 AFM | `arrowNavigateSuggest=false`、`suggestPreselect=false`、`afmSuggest=false` |
| `speed-typing` | 極速打字：游標橫向候選、聯想反白 | `panelPosition=cursor`、`cursorHorizontal=true`、`suggestPreselect=true`、`charSuggest=true`、`afmSuggest=false` |
| `local-ai` | 本機 AI 補句（macOS 26+；AFM 可獨立於聯想輸入開啟） | `suggestEnabled=true`、`afmSuggest=true`、`afmPauseSeconds=1.2`、`afmCandidateCount=2`、`afmDisplayTimeout=6.0` |
| `low-distraction` | 低干擾 | `showActivateToast=false`、`modeIndicatorStyle=off`、`suggestEnabled=false`、`showCodeHint=false` |
| `english-bilingual` | 英文雙語 | `englishSuggest=true`、`englishNextWord=true`、`englishPanelMode=cursor`、`englishToggleKey=shift` |
| `debug` | 除錯／開發（建議 `--suite dev`） | `debugMode=true`、`showCodeHint=true`、`composingCodeCase=lower` |

套用流程：先 `backup --out before.json` → `profile show <name>` → `profile apply <name> --dry-run` 看 diff → 去掉 `--dry-run` 套用 → 需要時 `restore before.json`。模版不碰 `commands.json`、API key，也不含風險鍵。

## 常見需求 → 怎麼改

| 使用者說 | 鍵 | 值 |
|---|---|---|
| 「一換 app 就回中文，我要記住」 | `inputModePolicy` | `remember`（預設） |
| 「全機一個中英模式」 | `inputModePolicy` | `global` |
| 「每次進 app 都要是中文」 | `inputModePolicy` | `resetChinese` |
| 「英文打完字自動接下去」 | `englishNextWord` | `true`（預設）/ `false` |
| 「英文候選窗不要跟游標」 | `englishPanelMode` | `fixed` / `inherit`（預設 `cursor`） |
| 「候選窗固定在底部」 | `panelPosition` | `fixed`（預設 `cursor`） |
| 「聯想詞擋方向鍵」 | `arrowNavigateSuggest` | `false` |
| 「關掉全部聯想」 | `suggestEnabled` | `false` |
| 「中文詞級聯想沒出現」 | `wordCorpus` | `wiki`（預設）/ `news` / `moedict` |
| 「聯想候選窗停留太久」 | `suggestDisplayTimeout` | `6.0`（0 = 不清除；只影響一般聯想與英文 next-word） |
| 「AFM 建議停留太久」 | `afmDisplayTimeout` | `6.0`（0 = 不清除） |
| 「快速關閉／開啟 AFM 補句」 | `afmSuggest`（或輸入法中打 `,,FM` + Space） | `false`／`true` |
| 「切英文的鍵改 caps lock」 | `englishToggleKey` | `capslock` / `both` / `none` |
| 「中文組字字碼想顯示大寫」 | `composingCodeCase` | `upper` / `lower`（預設；僅顯示，不改查表） |
| 「`,,TR` 剪貼簿翻譯想翻成別的語言」 | `translationTargetLanguage`（或指令後綴 `,,TRen`／`TRus`／`TRtw`／`TRcn`／`TRja` 單次覆寫） | `zh-Hant`（預設）/ `zh-Hans` / `en` / `ja` / `ko` / `fr` / `de` / `es` / `pt-BR` / `vi` / `th` / `id`；UI 在 設定 → 翻譯 → 系統翻譯 |
| 「想自訂 `,,TR<別名>` 翻譯指令」 | `translationCustomCommands` | JSON 物件字串，例如 `{"hk":"zh-Hant"}`；別名限 1–16 個英文字母、最多 64 筆，同名覆蓋內建別名；目標可選常用語言或有效 BCP-47 代碼（`ru`、`en-GB`）；UI 在 設定 → 翻譯 → 自定義翻譯指令 |
| 「關掉模式切換／Caps 大小寫提示」 | `showActivateToast` | `false`（統一模式 HUD 閘門；指令回饋／錯誤／拆碼／密碼欄位／首次提示／語料下載／LLM 結果不受影響） |
| 「一直顯示目前中／英模式（不改系統 menu bar 圖示）」 | `modeIndicatorStyle` | `off`（預設）/ `menubar`（獨立選單列指示器）/ `floating`（右下可拖曳狀態窗）/ `both`（兩者同時顯示）；可複選，只在 Yabomish 是目前 Input Source 時顯示 |
| 「右下狀態窗想更小／更大或更透明」 | `modeIndicatorFontSize`／`modeIndicatorBgOpacity` | 圖示大小 10–24（預設 13）；背景透明度 0.3–1.0（預設 0.85，只套底色）；右下狀態窗只顯示炸蝦標（彩色＝中文／單色＝英文），不再套用文字字型／字色／描邊 |
| 「想開打字機按鍵音」 | `typewriterSoundEnabled`／`typewriterSoundVolume` | 布林（預設 `false`）＋音量 0–1（預設 0.7）；UI 在 設定 → 介面，含試聽 |
| 「需要提醒的失敗想有提示音」 | `errorSoundEnabled`／`errorSoundVolume` | 布林（預設 `false`）＋音量 0–1（預設 0.7）；只針對翻譯／OCR、剪貼簿無文字／無圖片、AI／一鍵指令／`commands.json` 自訂指令失敗，不針對一般打字錯誤；UI 在 設定 → 介面 |

完整 90 鍵與允許值見 `docs/settings-reference.md`／`docs/settings-schema.json`。設定前先 `yabomishctl.py get <key>` 或 `schema --json` 確認型別，不要猜。

## 排障速查

### 中英標籤閃動（英文模式）

- **徵狀**：狀態列標籤在「中文／英文」間來回抖，打字仍出中文
- **觸發條件**：`inputModePolicy=global` **且** 已切英文；**預設 `remember` 不受影響**
- **root cause**：系統 `.English` input mode 是 TIS-disabled
  （`tsInputModeDefaultStateKey=false`），IM 推送 `.English` 被系統退回 container，
  global 政策拒收 → activateServer 重啟 → 再推，形成自持循環
- **臨時止血**：切回中文（`inputModePolicy` 改 `remember` 或 `resetChinese`）
- **不要做**：`TISEnableInputSource`（回 noErr 但 enabled 仍 false，無效）
- 診斷：`defaults read com.apple.inputsources AppleEnabledThirdPartyInputSources`
  看 `.English` 條目是否存在

### 切英文後 menu bar 圖示沒變

- 正常行為：menu bar 圖示顯示的是輸入方式（Input Source），不是 Yabomish 內部中英模式；Shift／Caps Lock 只切內部模式，圖示維持炸蝦（不是設定漏開）
- 目前模式看中央 HUD（中文 Yabo／英文 A）；要 menu bar 顯示 A 需切換到系統 ABC 輸入方式，屆時英文聯想、英文接續預測、AFM 英文續寫與 `,,` 指令不會作用
- 若使用者要常駐內部模式指示，可改 `modeIndicatorStyle=menubar`、`floating` 或 `both`（預設 `off`；選單列與右下狀態窗可獨立開關）；這只是額外自繪指示器，固定以炸蝦標顯示（彩色＝中文、單色 template＝英文，不使用「中／英／蝦」文字），不會改系統炸蝦圖示，切到 ABC 會自動隱藏。右下窗位置鍵為 `modeIndicatorX`／`modeIndicatorY`（刪除即回右下角預設）；外觀鍵為 `modeIndicatorFontSize`（圖示大小 10–24，預設 13）與 `modeIndicatorBgOpacity`（0.3–1.0，預設 0.85）

### 設定改了沒生效

1. 確認 domain 對不對（見上表）——dev 與 stable 是不同 suite
2. 確認有廣播（見上第 2 點）
3. 確認 IM 有載入：`debug.log` 裡找 `refreshSnapshot` 之後的相關行

### 語料沒下載 / 聯想沒詞

- 語料走 `corpus_manifest.json` 指向的 GitHub Release zip；
  手動看：`cat ~/Library/Application Support/<資料目錄>/corpus_manifest.json`
- 磁碟上的語料在 `~/Library/Application Support/<資料目錄>/`（`word_ngram.bin`、
  `english_bigram.bin`、`terms_*.bin` 等）
- 重下：刪掉 `corpus_manifest.json` 的對應 marker 後重啟 IM（或跑設定程式的詞庫頁）

### 除錯開關

```bash
python3 tools/yabomishctl.py set debugMode true --suite dev   # 寫 ~/Library/Application Support/YabomishDev/debug.log
# CLI 在 repo tools/；先讀 schema 再操作，不要手動 defaults write
```
