# YabomishPrefs 路由總審計(2026-12-16)

> 目的:解耦合前的完整事實盤點。所有結論附檔案證據。
> 範圍:YabomishIM/Sources/Prefs.swift(916 行)、YabomishPrefs/Sources/(23 檔)、IM 端全部消費者。

## 1. 現行路由全景

```
YabomishPrefs.app(13 個 tab)
  └─ PrefsStore.swift(app 側 store 層)
       └─ UserDefaults suite(名 = IM 的 bundle id)
            ├─[setter 同進程]→ refreshSnapshot() 立即重讀
            └─[跨進程]→ DistributedNotification "com.yabomish.prefsChanged"
                 └─ IM 端 refreshSnapshot()
                      └─ Snapshot(static,NSLock 保護,純記憶體)
                           ├─ 直讀:YabomishPrefs.<prop>(15 個檔案)
                           └─ 協議讀:IMEPreferences ← DefaultPreferences 橋接
                                └─ InputEngine / SuggestionEngine 等 Shared/ 層
```

**熱路徑紀律(必須保住)**:按鍵熱路徑不碰 UserDefaults——所有純量走 snapshot
(uncontended NSLock,數十 ns)。任何解耦方案不得破壞此性質。

## 2. 鍵盤點(60 純量鍵 + 動態鍵)


## 2.0 全鍵總表(解耦設計直接輸入)

層:T=打字行為 S=聯想智能 P=外觀面板 A=AI指令 D=領域詞庫 X=系統
nano:✓=需保留為偏好 f=行為固定無鍵 ✗=不適用

| key | 預設 | 層 | nano | 證據/備註 |
|---|---|---|---|---|
| autoCommit | false | T | f | engine;嘸蝦米唯一碼直送是固定語意 |
| fuzzyMatch | true | T | ✗ | IMEPreferences;模糊比對屬智能層 |
| showCodeHint | false | T | ✓ | 查碼提示,nano 已有 toast 實作 |
| punctuationPairing | false | T | ✗ | 成對標點,stable 功能 |
| homophoneAutoExit | false | T | ✗ | 同音字模式屬注音系 |
| homophoneMultiReading | false | T | ✗ | ZhuyinLookup |
| englishToggleKey | shift | T | f | nano 固定 shift 暫時英文 |
| allowSecureInput | false | T | ✓ | 安全場放行,行為鍵 |
| shiftDigitOutput | symbol | T | f | nano 固定 passthrough |
| englishSuggest | true | T | ✗ | nano 無英文模式 |
| suggestEnabled | true | S | ✗ | 引擎+IMEPreferences 雙消費者 |
| suggestStrategy | general | S | ✗ | ContextProfile 可覆寫 |
| suggestLayerOrder | [] | S | ✗ | 陣列,不在 snapshot |
| wordCorpus | wiki | S | ✗ | |
| charSuggest | true | S | ✗ | |
| emojiSuggest | true | S | ✗ | |
| emojiFirst | true | S | ✗ | |
| regionVariant | tw | S | ✗ | 兩岸用字;繁簡輸出是另一碼事 |
| suggestPreselect | false | S | ✗ | |
| bigramSuggest | ? | S | ✗ | ⚠️死鍵:無UI無讀者 |
| corpusVariant | lite | S | ✗ | ⚠️隱鍵:無UI,控制下載 |
| afmSuggest | false | S | ✗ | macOS 26+ 停頓補全 |
| afmCandidateCount | 2 | S | ✗ | |
| afmPauseSeconds | 1.2 | S | ✗ | |
| afmNextSentence | false | S | ✗ | |
| aiCommand | fm respond | A | ✗ | ,,AI 家族,Controller 單消費者 |
| aiMode | cli | A | ✗ | |
| aiBaseURL | 127.0.0.1 | A | ✗ | |
| aiModel | "" | A | ✗ | |
| aiAPIMode | chat_completions | A | ✗ | |
| aiExtra | "" | A | ✗ | |
| aiAPIKey | "" | A | ✗ | |
| panelPosition | cursor | P | ✓ | nano 已實作(追隨/固定) |
| cursorHorizontal | false | P | f | nano 固定橫式 |
| fixedAlignment | center | P | ✗ | nano 固定窗可拖記位,取代對齊鍵 |
| fixedAlpha | 0.85 | P | f? | nano 用毛玻璃,無透明度鍵;若要可加 |
| fixedYOffset | 8.0 | P | ✗ | 被拖曳記位取代 |
| fontSize | 16.0 | P | ✓ | nano 字級三檔已實作(15/19/24) |
| fixedFontSize | 18.0 | P | f | nano 統一字級,不分游標/固定 |
| highContrast | false | P | ✗? | 無障礙向,視取捨 |
| visualEffects | full | P | f | nano 固定毛玻璃 |
| spaceThumbHint 系列×6 | 關 | P | ✗ | 拇指提示,stable 專屬 |
| toastFontSize | 36 | P | f | nano toast 固定中字級 |
| toastOpacity | 1.0 | P | f | |
| toastFontStyle | system | P | ✗? | 個性字體,品味鍵,視取捨 |
| toastTextColor | #FFF | P | f | nano 走系統 label 色 |
| toastStroke×3 | 關 | P | ✗ | 描邊字 |
| showActivateToast | true | P | ✓? | nano 首次引導 toast 相關 |
| appearanceMode | auto | P | ✗ | 深淺強制;nano 跟系統 |
| domainOrder | [] | D | ✗ | 陣列 |
| <domain>動態鍵 | - | D | ✗ | 開放集合,無 schema |
| <domain>_pri | - | D | ✗ | |
| currentContext | nil | D? | ✗ | #if !MINIMAL 已隔離 |
| syncFolder | nil | X | ✗? | 同步;nano 用戶若多機也可議 |
| debugMode | false | X | f | nano 無 debug 管道,固定關 |
| pendingInputMode | - | X | ✗ | IPC 偽裝成偏好,應移除出 defaults |
| aiSetupDone | - | X | ✗ | prefs app 內部,正確隔離 |
| hasSeenWelcome | - | X | ✗ | 同上 |
| page | - | X | ✗ | 同上 |

**nano 真正需要的偏好鍵,全部盤點完只有 5+2**:
showCodeHint、allowSecureInput、panelPosition、fontSize、showActivateToast(?)、
外加 nano 自有 outputSimplified(不在 stable schema!)。
其餘行為 nano 全部固定語意——這就是「極簡」在設定層的精確定義。

### 2.1 輸入行為明細(InputTab 為主)
| key | 預設 | 消費者 | 備註 |
|---|---|---|---|
| autoCommit | false | IMEPreferences(→engine) | ContextProfile 可覆寫 |
| fuzzyMatch | true | IMEPreferences | ContextProfile 可覆寫 |
| showCodeHint | false | IMEPreferences | |
| punctuationPairing | false | IMEPreferences | macOS 預設 off |
| homophoneAutoExit | false | IMEPreferences | |
| homophoneMultiReading | false | ZhuyinLookup | |
| englishToggleKey | shift | Controller | 四值列舉,異常回落 shift |
| allowSecureInput | false | Controller | 密碼場也允許聯想 |
| shiftDigitOutput | symbol | Controller | |
| englishSuggest | true | Controller | |

### 2.2 聯想引擎(SuggestionTab)
| key | 預設 | 消費者 | 備註 |
|---|---|---|---|
| suggestEnabled | true | IMEPreferences + InputEngine | **唯一直達引擎層的鍵之一** |
| suggestStrategy | general | IMEPreferences | ContextProfile 可覆寫 |
| suggestLayerOrder | [] | IMEPreferences | 陣列,非純量不在 snapshot |
| wordCorpus | wiki | IMEPreferences | |
| charSuggest | true | IMEPreferences | |
| emojiSuggest / emojiFirst | true | IMEPreferences | |
| regionVariant | tw | IMEPreferences | |
| suggestPreselect | false | Controller | |
| bigramSuggest | ? | **無 UI、無讀者** | ⚠️ 死鍵嫌疑 |
| corpusVariant | lite | DataDownloader | **無 UI**——隱藏鍵,控制下載變體 |

### 2.3 AFM(SuggestionTab/AI)
| afmSuggest | false | Controller+IMEPreferences | macOS 26+ |
| afmCandidateCount | 2 | 同上 | 夾限 1...3 |
| afmPauseSeconds | 1.2 | 同上 | 夾限 0.6/2.0 |
| afmNextSentence | false | 同上 | 與續寫互斥 |

### 2.4 AI 指令(AITab)
aiCommand / aiMode / aiBaseURL / aiModel / aiAPIMode / aiExtra / aiAPIKey
——全部只有 YabomishInputController 一個消費者(`,,AI` 指令家族)。

### 2.5 選字框外觀(CandidateTab)
panelPosition / cursorHorizontal / fixedAlignment / fixedAlpha / fixedYOffset /
fontSize / fixedFontSize / highContrast / visualEffects / toastFontStyle(共享)/
spaceThumbHint 六鍵(開關、透明度、尺寸、模式、左色、右色)
——消費者幾乎全在 CandidatePanel.swift。**這組是 nano 唯一需要的外观子集。**

### 2.6 Toast/介面(ToastTab、InterfaceTab)
toastFontSize / toastOpacity / toastFontStyle / toastTextColor /
toastStroke 三鍵 / showActivateToast / appearanceMode
——appearanceMode **只經 resolvedAppearance 計算屬性間接讀**,掃描層不可見。

### 2.7 領域詞庫(DomainsTab ×2)
**動態鍵**:`<domain>` = bool、`<domain>_pri` = int——不在快照,
走 `domainEnabled()/domainPriority()` 函數,domain 集合運行時才知道。
domainOrder(陣列)控制排序。**這是鍵schema 裡唯一的開放集合。**

### 2.8 語境系統(ContextBar/ContextProfileEditor)
currentContext + ContextProfile 結構體(name/icon/code/inputMode +
可覆寫子集:suggestEnabled/suggestStrategy/suggestLayerOrder/charSuggest/
wordCorpus/regionVariant/fuzzyMatch/autoCommit/domainOrder/domainEnabled)
⚠️ **覆寫語意是破壞性的**:套用 profile 時把值**直接寫死進 defaults**
(Prefs.swift:908-911),不是解析時疊加——切走後原值不可恢復。

### 2.9 跨進程/系統鍵
| key | 用途 | 備註 |
|---|---|---|
| syncFolder | 同步資料夾 | CINTable+FreqTracker 讀 |
| debugMode | 除錯日誌 | DebugLog |
| pendingInputMode | **暫態握手鍵**——寫入→廣播→讀走→刪除 | 濫用 defaults 當 IPC |
| aiSetupDone / hasSeenWelcome / page | prefs app 內部狀態 | 不進 IM,合理 |

## 3. 關鍵發現(按嚴重度)

1. **解析語意不純**:ContextProfile 覆寫 = 破壞性覆寫 defaults。
   「當前有效偏好」= defaults 內容,無法回答「使用者原本設了什麼」。
   這是路由最混的一層,也是解耦最該先切的。
2. **死鍵/隱鍵**:bigramSuggest(無 UI 無讀者)、corpusVariant(無 UI,
   控制下載行為!)、appearanceMode(間接讀)。鍵的真實消費者圖譜
   與表面 UI 不一致——正是不抽象化會腐敗的實證。
3. **IPC 濫用 defaults**:pendingInputMode 是訊息不是偏好,
   與 60 個真偏好混居同一命名空間。
4. **動態鍵開放集合**:domain 鍵無 schema、無型別保證,
   與靜態鍵混在同一 suite。
5. **IMEPreferences 協議只蓋 17 個 prop**:Shared/ 引擎層已解耦,
   但 CandidatePanel/Controller 層仍直讀 YabomishPrefs——兩層風格不一。

## 4. 已有的抽象胚芽(解耦不是從零開始)

| 胚芽 | 位置 | 狀態 |
|---|---|---|
| IMEPreferences 協議 + DefaultPreferences 橋 | Shared/IMEPreferences.swift | ✅ 引擎層已用,可擴展 |
| `#if MINIMAL` + no-op 型別保留 | BigramSuggest/CommaCommandRunner/DomainOrderManager | ✅ 正是提議的空實作紀律,但覆蓋不全 |
| suite 名隨 bundle id 自動隔離 | Prefs.swift:13 | ✅ dev/stable 已實證,nano 同法適用 |
| PrefsStore(app 側單一 store) | YabomishPrefs/Sources | ✅ UI 不直碰 defaults |
| Snapshot 熱路徑快照 | Prefs.swift:18-200 | ✅ 效能紀律,解耦必守 |

## 5. 解耦方向(記錄時點的判斷,待討論)

1. **鍵分層**:打字行為(核心)｜聯想智能(模組)｜外觀(面板)｜AI/指令(工具)|
   領域詞庫(資料)｜系統(同步/除錯)。每層一個 protocol,對齊 IMEPreferences 模式;
   nano 核心只需要第一層 + 外觀子集。
2. **capability 單一事實源**:每個模組宣告自己讀哪些鍵;prefs app 按 variant
   查表決定顯示——而非現在的「全部顯示、壞了自知」。
3. **ContextProfile 覆寫語意改解析時疊加**(defaults 保持使用者原值,
   有效值 = base ⊕ profile overlay)——這是獨立於 variant 工作的正確性修復。
4. **pendingInputMode 移出 defaults**:XPC/分散通知 payload 才是正道。
5. **動態 domain 鍵收編為單一 plist 型鍵**(一個 dictionary 鍵取代開放集合),
   schema 可驗、可遷移。

## 6. 尚未回答(給後續決策)

(已回答,見 §7)

- lite 與 full 的 capability 差異目前是什麼?(corpusVariant 隱鍵之外)
- MINIMAL 的完整覆蓋清單——哪些模組已切、哪些還漏
- prefs app 的 `-prefsSuite` 參數機制能否直接複用為多 variant 管理

## 7. 三個未答問題的 answer(2026-12-16 查證)

### Q1: lite/full 差異——**程式碼零差異,純資源打包軸**
同一批 swift 原始碼、同一份 binary。差異只在 DMG 內捆綁的資源:
- dl(預設):無語料,首次啟用下載(~15MB 或 ~100MB,由 corpusVariant 隱鍵決定)
- lite:基礎語料進 DMG(bigram/trigram/word_ngram/chengyu/phrases/ner/yoji/region/emoji)
- full:lite + terms_*.bin 28 部專業詞典
**lite/full 根本不是 capability 軸**——功能全集完全相同,只是語料在包內還是線上。

### Q2: MINIMAL 覆蓋——**比預期完整得多**
`#if MINIMAL` 已切除(git 70ce05e 驗證):
- WikiCorpus 整層(詞庫/專業詞典/成語/萌典/兩岸/emoji)——no-op 型別保留
- SuggestionEngine、BigramSuggest——同上
- DomainOrderManager、ContextProfile、UserSnippets——全檔編出
- AFM 聯想、sg AI 指令、語料下載觸發——全部編出
**nano = min 模式編譯 + 身分置換(bundle id/名稱/圖示)+ 無 prefs app。**
原版架構本来就是「單一 codebase、編譯期 variant」—— user's instinct 與原設計一致。

### Q3: -prefsSuite——直接可複用
prefs app 以啟動參數 `-prefsSuite <suite>` 指定目標 suite(NSArgumentDomain
自動收入 standard defaults),預設 stable bundle id。nano 接入 = 用 nano suite
啟動同一個 app。**機制零改造,缺的只是 capability 驅動的介面隱藏。**

### 戰略結論修正
原架構方向正確,失敗在執行層:
1. 邊界紀律不完整——編出的功能在選單/行為層漏出(issue #28 類)
2. god class(Controller 1786 行)讓 `#if` 手術脆弱
3. nano「無偏好設定程式」是逃避而非設計——該做的是 capability 驅動隱藏
4. 導入引導在 nano 情境的 bug 未修(alert blocking 等)

NanoIM 重寫的戰略角色因此確定:**不是新產品線,是統一核心極簡管線的種子**——
直解析 cin(免除 bin 編譯與其 v0/v1 位元組bug 類)、簡化按鍵語意、新選字框,
作為統一核心重構時的移植材料。


## 8. 恢復統一編譯線的必修清單(同批修,不可分次——否則漏出重蹈)

1. **menu() 零守衛實證**:YabomishInputController.menu() 內 `#if MINIMAL` 計數 = 0。
   min/nano 編譯下所有選單項照樣顯示——AFM、偏好設定(指向不存在的 app!)、
   語料功能全成看得見的壞功能。修復:選單項逐一對齊 capability,無則不建。
2. **isDev 硬編碼三處**(HelpTab:10 / PrefsStore:15 / ShortcutTab:441):
   全是 `.contains("Dev")` 字串匹配。多 variant 管理需泛化為
   suite → variant 的映射偵測,而非字串特徵猜測。
3. **語料下載觸發**:activateServer 的 dl 下載路徑雖有 `#if !MINIMAL`,
   但恢复编译线时须回归验证 nano 进程全程無網路活動。


## 9. variant 行為語意記錄(2026-12-16 定案)

### autoCommit(自動送字)
- **機制缺陷實證**:自動送字與嘸蝦米空白鍵節奏衝突——送字後反射性補按的
  space 在空組字下穿透成字面空格,最多見於標點前(句尾節奏使然)。
  使用者回報實測確認,非偏好問題而是互動缺陷。
- **定案**:做成備選鍵,**預設關**。鍵名 `autoCommit` 與 stable 對齊
  (stable 同鍵同語意同預設——統一核心時零遷移)。
- nano 實作:輸入法選單勾選項,套件 UserDefaults 持久化;
  消費點 NanoInputController.swift:219 已加閘。
- in-process 雙向驗證(空字串 suite 技巧):
  OFF:aab 保留組字、space 才送 鎯 ✓;ON:aab 立即送 鎯 ✓
