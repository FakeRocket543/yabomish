---
name: yabomish-settings
description: Help configure or troubleshoot the Yabomish macOS input method (嘸蝦米/無蝦米 with English next-word) via its UserDefaults keys. Use when asked to change a Yabomish setting, diagnose why a setting "didn't apply", or debug the input mode label / candidate panel / corpus download.
---

# Yabomish 設定協助

適用版本：**≥ 0.5.5-beta.3**。更舊的安裝沒有 `composingCodeCase`（beta.3 起）、`showActivateToast` 的模式提示統一閘門語意（beta.3 起；更早只控制切入提示）、`englishNextWord` / `englishPanelMode` / `inputModePolicy=global`（beta.1 起）這些鍵——先確認使用者版本再套表。

## 三件事先搞清楚，否則改了一定沒效

### 1. 三個 variant 是三個獨立的 UserDefaults suite

| variant | bundle id | suite (defaults domain) | 資料目錄 |
|---|---|---|---|
| stable | `com.yabomishim.inputmethod.YabomishIM` | 同名 | `~/Library/Application Support/Yabomish/` |
| dev | `com.yabomishim.inputmethod.YabomishIMDev` | 同名 | `~/Library/Application Support/YabomishDev/` |
| nano | `com.yabomishim.inputmethod.YabomishIMNano` | 同名 | `~/Library/Application Support/YabomishNano/` |

**改錯 domain 是最常見的錯**：使用者說「我在用 dev 版」，就要寫
`com.yabomishim.inputmethod.YabomishIMDev`，不是 stable 的那個。

讀現值：
```bash
defaults read <domain> <key>
```

### 2. 改了要廣播，IM 才會即時生效

IM 在記憶體裡有一份 snapshot（`YabomishPrefs._snapshot`），只在
`refreshSnapshot()` 時重讀。設定程式（`YabomishPrefs.app`）的每個 setter 都會
自動 `postChange()`，所以 **GUI 改的即時生效**；但 `defaults write` 不會通知 IM。

兩個選項（任一）：
```bash
# A. 廣播（推薦，不重啟）
osascript -e 'tell application "System Events" to do shell script "echo"'
# 真正的廣播（DistributedNotificationCenter 名稱）:
# com.yabomish.prefsChanged
python3 - <<'PY'
import subprocess
subprocess.run(["osascript", "-e",
  'use framework "Foundation"\n'
  'NSDistributedNotificationCenter.defaultCenter().postNotificationName("com.yabomish.prefsChanged", object:nil)'])
PY

# B. 重啟 IM（重登入或切換輸入法讓它重新載入）
killall YabomishIM  # 系統會在下一次切換輸入法時重新啟動
```

> 驗證：改完讀 `~/Library/Application Support/<資料目錄>/debug.log`
> （需 `debugMode=1`）看有沒有 `refreshSnapshot` 之後的行為變化。

### 3. 鍵表別手寫，查生成的參考

`docs/settings-reference.md` 是從 `Prefs.swift` 的 `loadSnapshot()` 與
`PrefsStore.swift` 的 `forKey:` 字面值生成的（81 鍵，含型別與預設值）。
改了 prefs 就重跑：

```bash
python3 tools/gen_prefs_table.py           # 重生 docs/settings-reference.md
python3 tools/gen_prefs_table.py --check   # CI/發版前確認沒 drift
```

**不要憑記憶猜鍵名**——`forKey` 字面值與 Swift 屬性名不一定同名
（例如 `pendingInputMode` 沒有同名屬性）。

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
| 「AFM 建議停留太久」 | `afmDisplayTimeout` | `6.0`（0 = 不清除） |
| 「快速關閉／開啟 AFM 補句」 | `afmSuggest`（或輸入法中打 `,,FM` + Space） | `false`／`true` |
| 「切英文的鍵改 caps lock」 | `englishToggleKey` | `capslock` / `both` / `none` |
| 「中文組字字碼想顯示大寫」 | `composingCodeCase` | `upper` / `lower`（預設；僅顯示，不改查表） |
| 「關掉模式切換／Caps 大小寫提示」 | `showActivateToast` | `false`（統一模式 HUD 閘門；指令回饋／錯誤／拆碼／密碼欄位／首次提示／語料下載／LLM 結果不受影響） |
| 「一直顯示目前中／英模式（不改系統 menu bar 圖示）」 | `modeIndicatorStyle` | `off`（預設）/ `menubar`（獨立選單列指示器）/ `floating`（右下可拖曳狀態窗）/ `both`（兩者同時顯示）；可複選，只在 Yabomish 是目前 Input Source 時顯示 |
| 「右下狀態窗想更小／更大或更透明」 | `modeIndicatorFontSize`／`modeIndicatorBgOpacity` | 字級 10–24（預設 13）；背景透明度 0.3–1.0（預設 0.85，只套底色）；字型／字色／描邊沿用 `toastFontStyle`／`toastTextColor`／`toastStroke` 等共用鍵 |

完整 81 鍵見 `docs/settings-reference.md`。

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
- 若使用者要常駐內部模式指示，可改 `modeIndicatorStyle=menubar`、`floating` 或 `both`（預設 `off`；選單列與右下狀態窗可獨立開關）；這只是額外自繪指示器，不會改系統炸蝦圖示，切到 ABC 會自動隱藏。右下窗位置鍵為 `modeIndicatorX`／`modeIndicatorY`（刪除即回右下角預設）；外觀鍵為 `modeIndicatorFontSize`（10–24，預設 13）與 `modeIndicatorBgOpacity`（0.3–1.0，預設 0.85），字型／字色／描邊沿用 `toast*` 共用鍵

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
defaults write <domain> debugMode -bool true   # 寫 ~/Library/Application Support/<資料目錄>/debug.log
```
