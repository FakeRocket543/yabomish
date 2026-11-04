# Prefs↔UI 對齊矩陣（2026-10-31 / 0.4.11-pre）

## 全量 key（52 個，PrefsStore.swift + Prefs.swift defaults 讀點）

狀態：✅=設定程式有綁定 ⚪=刻意無UI（內部機制） ❌=應補

### 輸入/聯想（SuggestionTab・full）
suggestEnabled ✅ / suggestStrategy ✅ / wordCorpus ✅ / regionVariant ✅
charSuggest ✅ / emojiSuggest ✅ / emojiFirst ✅ / suggestPreselect ✅
shiftDigitOutput ✅ / fuzzyMatch ✅ / punctuationPairing ✅
homophoneAutoExit ✅ / homophoneMultiReading ✅

### 候選窗/模式提示/介面（CandidateTab/ToastTab/InterfaceTab）
fontSize ✅ fixedFontSize ✅ toastFontSize ✅ toastOpacity ✅ toastFontStyle ✅
toastTextColor ✅ toastStroke ✅ toastStrokeColor ✅ toastStrokeWidth ✅
visualEffects ✅ appearanceMode ✅ fixedAlpha ✅ panelPosition ✅
cursorHorizontal ✅ fixedAlignment ✅ fixedYOffset ✅
spaceThumbHint ✅ spaceThumbHintOpacity ✅ spaceThumbHintSize ✅
highContrast ✅ showActivateToast ✅ debugMode ✅

### 切換/英數（SwitchTab/EnglishTab）
englishToggleKey ✅ englishSuggest ✅ allowSecureInput ✅

### AI（AITab — 新頁）
aiMode ✅ aiCommand ✅ aiBaseURL ✅ aiModel ✅ aiAPIKey ✅
aiAPIMode ✅(寫死 chat_completions,runAIHTTP gate 後端一致)

### 資料/同步
syncFolder ✅(關於→NSOpenPanel) currentContext ✅(ContextBar)
domainOrder ✅ domainStates(動態) ✅

### 刻意無 UI（⚪）
pendingInputMode — IM 端 mode 切換暫存槽（activateServer 消費即清）
prefsSuite — dev prefs app 啟動參數（launch script 傳入）
corpusVariant — 安裝時 lite/full 選擇（onboarding/安裝腳本，非偏好）
hasSeenWelcome — 首啟旗標
bigramSuggest — 遺留 key，migrate 後清掉

## commands.json type 覆蓋
preset → AITab PresetRow 編輯器 ✅（merge 保留其他 type）
text/execute/open/url/shell → 無 GUI ⚪（檔案導向；,,E 編輯器可改）

## MINIMAL 對齊
- SuggestionTab/DomainsTab/ContextProfile 整檔 #if !MINIMAL → IM min 的
  SuggestionEngine 也是 stub → 對齊（min 沒聯想功能就沒設定頁）
- AI 相關 key 全部無 gate → ,,AI/preset 在 min 編譯、UI 也開 → 對齊
- navItems min 有 AI(9)/說明(7)/關於(8)，缺聯想/詞庫/專業詞庫 → 與功能面一致
- suggestEnabled 在 min 仍可讀寫（,,SG 指令）但無 UI → ⚪ 刻意（檔案/指令可切）

## 結論：無 ❌ 缺漏；3 個 ⚪ 刻意無 UI；min/full 對齊。
