# Yabomish 設定參考（自動生成）

> **勿手改本檔** — 由 `tools/gen_prefs_table.py` 從 `YabomishIM/Sources/Prefs.swift`
> 與 `YabomishPrefs/Sources/PrefsStore.swift` 的 `forKey:` 字面值生成（鍵名／預設值以
> IM 的 `loadSnapshot()` 為權威）。改了 prefs 就重跑：`python3 tools/gen_prefs_table.py`
> 機器可讀 schema：`docs/settings-schema.json`；CLI：`tools/yabomishctl.py`。

共 103 個鍵。**改完設定要讓 IM 收到廣播才即時生效**：`tools/yabomishctl.py` 會自動廣播；
`defaults write <suite> <key> <value>` 不會通知 IM，需重啟 IM 或補發
`com.yabomish.prefsChanged` 分散式通知。

動態鍵：`domain_*`（專業詞庫開關，bool，由設定程式或 ContextProfile 管理）與 `appModeMemory`、`downloadedCorpusVariant`、`globalEnglishMode`（IM 執行期狀態，通常不需手動設定）不在固定清單。

## AI

| 鍵 | 型別 | 預設 | 允許值／範圍 | 備註 |
|---|---|---|---|---|
| `aiAPIKey` | string | `""` | 敏感；不含 nano | AI API key（敏感；由設定程式管理 Keychain；CLI 只讀遮蔽、不寫入、不匯出、不進模版） |
| `aiAPIMode` | string | `"chat_completions"` | 允許：chat_completions；不含 nano | API 請求格式（目前僅 chat_completions） |
| `aiBaseURL` | string | `"http://127.0.0.1:11434/v1"` | 格式：^https?://；風險鍵；不含 nano | HTTP API base URL（需 http:// 或 https://；aiMode=http 時使用） |
| `aiCommand` | string | `"/usr/bin/fm respond {prompt}"` | 風險鍵；不含 nano | 本機指令樣板（argv 以空白切；{prompt}/{clip} 佔位符；CLI 只寫設定不執行） |
| `aiExtra` | string | `""` | 格式：JSON 物件或空字串；不含 nano | 進階 JSON body 參數（空字串或 JSON 物件字串） |
| `aiMode` | string | `"cli"` | 允許：cli／http；不含 nano | AI 後端：cli=本機指令／http=API 端點 |
| `aiModel` | string | `""` | 不含 nano | API 模型名稱（aiMode=http 時使用） |
| `aiSetupDone` | bool | `false` | 不含 nano | AI 精靈是否完成過（設定程式本地） |

## MCP

| 鍵 | 型別 | 預設 | 允許值／範圍 | 備註 |
|---|---|---|---|---|
| `mcpEnabled` | bool | `false` |  | 本機 MCP helper 開關（#107；預設關；只綁 127.0.0.1，不自動開隧道） |
| `mcpPort` | int | `8080` | 範圍：1024–65535 | 本機 MCP helper 監聽埠號（1024–65535，預設 8080；無效值回落 8080） |
| `mcpVaultPath` | string | `""` | 風險鍵 | MCP vault 根目錄（由設定程式 NSOpenPanel 選取，需存在且可寫；空字串＝停用 vault 工具） |

## Space 拇指提示

| 鍵 | 型別 | 預設 | 允許值／範圍 | 備註 |
|---|---|---|---|---|
| `spaceThumbHint` | bool | `false` |  |  |
| `spaceThumbHintLeftColor` | string | `"#FF9500"` | 格式：#RRGGBB | 左手拇指提示色（#RRGGBB） |
| `spaceThumbHintMode` | string | `"cursor"` | 允許：cursor／always | 拇指提示顯示時機 |
| `spaceThumbHintOpacity` | double | `0.35` | 範圍：0.1–1.0 | 拇指提示透明度 |
| `spaceThumbHintRightColor` | string | `"#32ADE6"` | 格式：#RRGGBB | 右手拇指提示色（#RRGGBB） |
| `spaceThumbHintSize` | double | `8.0` | 範圍：4.0–16.0 | 拇指提示大小（pt） |

## 候選窗

| 鍵 | 型別 | 預設 | 允許值／範圍 | 備註 |
|---|---|---|---|---|
| `composingCodeCase` | string | `"lower"` | 允許：lower／upper | 中文組字字碼顯示大小寫（lower=abc／upper=ABC；僅顯示，不影響查表） |
| `cursorHorizontal` | bool | `false` | 依賴：panelPosition=cursor | 游標模式候選橫向排列 |
| `fixedAlignment` | string | `"center"` | 允許：left／center／right；依賴：panelPosition=fixed | 固定窗水平對齊 |
| `fixedAlpha` | double | `0.85` | 範圍：0.3–1.0；依賴：panelPosition=fixed | 固定窗透明度 |
| `fixedAvoidance` | string | `"raise"` | 允許：off／raise／followCursor；依賴：panelPosition=fixed | 固定窗碰撞迴避 |
| `fixedAvoidanceGap` | double | `8.0` | 範圍：0.0–40.0；依賴：panelPosition=fixed、fixedAvoidance=raise | 自動抬升間隙（px） |
| `fixedFontSize` | double | `18.0` | 範圍：10.0–30.0；依賴：panelPosition=fixed | 固定窗字級 |
| `fixedYOffset` | double | `8.0` | 範圍：0.0–64.0；依賴：panelPosition=fixed | 固定窗 Y 位移（pt） |
| `panelPosition` | string | `"cursor"` | 允許：cursor／fixed | 候選窗位置：cursor=跟隨游標／fixed=固定底部 |

## 同音字

| 鍵 | 型別 | 預設 | 允許值／範圍 | 備註 |
|---|---|---|---|---|
| `homophoneAutoExit` | bool | `false` |  | 同音字選字後自動退出 |
| `homophoneMultiReading` | bool | `false` |  | 同音字多音字讀音 |

## 字級

| 鍵 | 型別 | 預設 | 允許值／範圍 | 備註 |
|---|---|---|---|---|
| `fontSize` | double | `16.0` | 範圍：10.0–30.0；依賴：panelPosition=cursor | 游標模式候選字級 |

## 提示

| 鍵 | 型別 | 預設 | 允許值／範圍 | 備註 |
|---|---|---|---|---|
| `modeIndicatorBgOpacity` | double | `0.85` | 範圍：0.3–1.0；依賴：modeIndicatorStyle∈{floating／both} | 右下狀態窗背景透明度（只套底色） |
| `modeIndicatorFontSize` | double | `13.0` | 範圍：10.0–24.0；依賴：modeIndicatorStyle∈{floating／both} | 右下狀態窗圖示大小（pt） |
| `modeIndicatorStyle` | string | `"off"` | 允許：off／menubar／floating／both | 常駐模式指示器（off 預設；選單列與右下狀態窗可複選） |
| `modeIndicatorX` | double | （未設定） | 範圍：0.0–20000.0；依賴：modeIndicatorStyle∈{floating／both} | 右下狀態窗 X 座標（unset=預設位置） |
| `modeIndicatorY` | double | （未設定） | 範圍：0.0–20000.0；依賴：modeIndicatorStyle∈{floating／both} | 右下狀態窗 Y 座標（unset=預設位置） |
| `showActivateToast` | bool | `true` |  | 模式提示統一總開關（HUD；指令回饋與錯誤不受影響） |
| `showCodeHint` | bool | `false` |  |  |
| `toastFontSize` | double | `36.0` | 範圍：20.0–72.0 | 模式提示字級（pt） |
| `toastFontStyle` | string | `"system"` | 允許：system／rounded／serif／heiti／kaiti | 候選／提示字型 |
| `toastOpacity` | double | `1.0` | 範圍：0.3–1.0 | 模式提示透明度 |
| `toastStroke` | bool | `false` |  |  |
| `toastStrokeColor` | string | `"#000000"` | 格式：#RRGGBB；依賴：toastStroke=True | 描邊色（#RRGGBB） |
| `toastStrokeWidth` | double | `1.0` | 範圍：0.5–4.0；依賴：toastStroke=True | 描邊粗細（px） |
| `toastTextColor` | string | `"#FFFFFF"` | 格式：#RRGGBB | 候選／提示文字色（#RRGGBB） |

## 模式

| 鍵 | 型別 | 預設 | 允許值／範圍 | 備註 |
|---|---|---|---|---|
| `inputModePolicy` | string | `"remember"` | 允許：remember／resetChinese／resetEnglish／global | 輸入模式策略 |

## 繁簡

| 鍵 | 型別 | 預設 | 允許值／範圍 | 備註 |
|---|---|---|---|---|
| `outputSimplified` | bool | `false` |  | 繁體送出前轉簡體 |
| `regionVariant` | string | `"tw"` | 允許：tw／cn；不含 nano | 地區用詞（tw 臺灣／cn 中式） |

## 翻譯

| 鍵 | 型別 | 預設 | 允許值／範圍 | 備註 |
|---|---|---|---|---|
| `translationCustomCommands` | string | `""` | 格式：JSON 物件 alias→BCP-47（別名 1–16 字母、最多 64 筆） | 自定義 ,,TR<alias> 翻譯指令（設定 → 翻譯；JSON 物件：alias → BCP-47；別名 1–16 字母、最多 64 筆；空字串=無） |
| `translationTargetLanguage` | string | `"zh-Hant"` | 允許：zh-Hant／zh-Hans／en／ja／ko／fr／de／es／pt-BR／vi／th／id | 系統翻譯（,,TR）目標語言（設定 → 翻譯；預設 zh-Hant；,,TR<lang> 可單次覆寫） |

## 聯想

| 鍵 | 型別 | 預設 | 允許值／範圍 | 備註 |
|---|---|---|---|---|
| `arrowNavigateSuggest` | bool | `true` | 依賴：suggestEnabled=True；不含 nano | 聯想態方向鍵瀏覽候選（關閉＝穿透給 app） |
| `charSuggest` | bool | `true` | 依賴：suggestEnabled=True；不含 nano | 字級聯想 |
| `emojiFirst` | bool | `true` | 依賴：suggestEnabled=True；不含 nano | Emoji 聯想優先 |
| `fuzzyMatch` | bool | `true` | 依賴：suggestEnabled=True；不含 nano | 模糊比對 |
| `suggestDisplayTimeout` | double | `6.0` | 範圍：0.0–10.0；依賴：suggestEnabled=True；不含 nano | 一般聯想候選窗停留秒數（0=不清除；0–10 秒） |
| `suggestEnabled` | bool | `true` | 不含 nano | 聯想輸入總開關 |
| `suggestLayerOrder` | string_array | `[]` | 不含 nano | 聯想層完整順序（字串陣列；空＝依策略推導） |
| `suggestPreselect` | bool | `false` | 依賴：suggestEnabled=True；不含 nano | 聯想列預先反選第一個候選 |
| `suggestStrategy` | string | `"general"` | 允許：general／domain／char；依賴：suggestEnabled=True；不含 nano | 聯想策略：general 一般／domain 專業／char 舊字級策略（SuggestionLayerOrder 舊鍵相容） |
| `wordCorpus` | string | `"wiki"` | 允許：wiki／news／moedict；依賴：suggestEnabled=True；不含 nano | 中文詞級聯想語料 |

## 英文

| 鍵 | 型別 | 預設 | 允許值／範圍 | 備註 |
|---|---|---|---|---|
| `engFontName` | string | `""` | 依賴：englishStyleLinked=False | 英文候選字體（空＝沿用中文） |
| `engPanelAlpha` | double | `0.0` | 範圍：0.0–1.0；依賴：englishStyleLinked=False | 英文固定窗透明度（0=沿用 fixedAlpha；0.3–1.0 覆寫） |
| `engTextColor` | string | `""` | 格式：#RRGGBB（可空）；依賴：englishStyleLinked=False | 英文候選字色（空＝沿用中文；#RRGGBB） |
| `englishNextWord` | bool | `true` | 依賴：englishSuggest=True | 英文 next-word 預測 |
| `englishPanelMode` | string | `"cursor"` | 允許：cursor／fixed／inherit | 英文候選窗定位 |
| `englishStyleLinked` | bool | `true` |  | 英文候選樣式跟隨中文（true）；false 時 eng* 三鍵生效 |
| `englishSuggest` | bool | `true` |  | 英文字典補全聯想 |
| `englishToggleKey` | string | `"shift"` | 允許：shift／capslock／both／none | 中英切換鍵 |

## 詞庫

| 鍵 | 型別 | 預設 | 允許值／範圍 | 備註 |
|---|---|---|---|---|
| `domainOrder` | string_array | `[]` | 不含 nano | 專業詞庫排序（字串陣列） |

## 輸入

| 鍵 | 型別 | 預設 | 允許值／範圍 | 備註 |
|---|---|---|---|---|
| `wordQuickAdvEnabled` | bool | `false` |  | 蝦米詞快拼 adv（納入專業詞庫詞彙並優先；專業詞庫頁開關） |
| `wordQuickEnabled` | bool | `false` |  | 蝦米詞快拼（實驗；3／4 碼詞輸入；預設關；需先匯入 sharedDir/word_quick.tsv） |
| `wordQuickGeneralDictEnabled` | bool | `false` |  | 蝦米詞快拼一般詞庫（納入一般詞庫頁已啟用的一般詞典詞彙並優先；一般詞庫頁開關） |
| `wordQuickPattern` | string | `"HHHH"` | 格式：^[HT]{4,5}$ | 4 字詞排列（蝦米詞快拼）：每位置 H=首碼／T=尾碼（預設 HHHH；補碼 HHHHT＝每字首碼＋末字尾碼，共 5 碼） |
| `wordQuickPattern3` | string | `"HHH"` | 格式：^[HT]{3,4}$ | 3 字詞排列（蝦米詞快拼）：每位置 H=首碼／T=尾碼（預設 HHH；補碼 HHHT＝每字首碼＋末字尾碼，共 4 碼） |
| `wordQuickUseMoedict` | bool | `true` |  | 蝦米詞快拼語料：萌典（預設開） |
| `wordQuickUseNews` | bool | `true` |  | 蝦米詞快拼語料：新聞詞頻（預設開） |
| `wordQuickUseWiki` | bool | `true` |  | 蝦米詞快拼語料：維基詞頻（預設開） |
| `wordQuickWikiThreshold` | int | `100` | 允許：50／100／200 | 蝦米詞快拼 Wiki 詞頻門檻（50 廣／100 精簡／200 嚴） |

## 其他

| 鍵 | 型別 | 預設 | 允許值／範圍 | 備註 |
|---|---|---|---|---|
| `afmCandidateCount` | int | `2` | 範圍：1–3；依賴：afmSuggest=True；不含 nano | AFM 候選數（1–3） |
| `afmDisplayTimeout` | double | `6.0` | 範圍：0.0–10.0；依賴：afmSuggest=True；不含 nano | AFM 建議顯示秒數（0=不清除；0–10 秒） |
| `afmInEnglishMode` | bool | `false` | 依賴：afmSuggest=True；不含 nano | 英數模式 AFM 續寫 opt-in |
| `afmNextSentence` | bool | `false` | 依賴：afmSuggest=True；不含 nano | AFM 下一句建議模式 |
| `afmPauseSeconds` | double | `1.2` | 範圍：0.5–10.0；依賴：afmSuggest=True；不含 nano | AFM 停頓觸發秒數（0.5–10 秒） |
| `afmSuggest` | bool | `false` | 不含 nano | Apple Foundation Models 停頓補全（macOS 26+；獨立於聯想輸入） |
| `allowSecureInput` | bool | `false` | 風險鍵 | 密碼／安全欄位放行（安全期間 debug 與學習靜音） |
| `appearanceMode` | string | `"auto"` | 允許：auto／light／dark | 介面外觀 |
| `autoCommit` | bool | `false` | 不含 nano |  |
| `bigramSuggest` | bool | `false` | 已淘汰 | 已遷移（舊版聯想總開關） |
| `corpusVariant` | string | `"lite"` | 允許：lite／full／none | 語料下載等級（none=不下載，已裝語料照用） |
| `currentContext` | string | （未設定） | 格式：^([a-z]{2})?$；風險鍵；不含 nano | 目前語境碼（兩個小寫字母或空） |
| `debugMode` | bool | `false` |  | 寫 debug.log |
| `emojiSuggest` | bool | `true` | 依賴：suggestEnabled=True；不含 nano | Emoji 聯想 |
| `errorSoundEnabled` | bool | `false` |  | 需要提醒的失敗提示音（設定 → 介面；預設關；不針對一般打字錯誤） |
| `errorSoundVolume` | double | `0.7` | 範圍：0.0–1.0；依賴：errorSoundEnabled=True | 錯誤提示音音量（0–1，預設 0.7；設定 → 介面） |
| `hasSeenWelcome` | bool | `false` |  | 精靈是否已看過（設定程式本地） |
| `highContrast` | bool | `false` |  | 高對比模式 |
| `pendingInputMode` | string | `null` | 內部；不含 nano | 內部：跨進程 pending 模式，讀後即移除 |
| `prefsSuite` | string | `""` | 內部 | 內部：dev/nano 啟動參數指定 suite |
| `proofreadEnabled` | bool | `false` |  | 本機 deterministic 輸入校訂提示（重複字詞／詞庫查無此詞；預設關、不自動改字） |
| `punctuationPairing` | bool | `false` |  | 標點配對 |
| `shiftDigitOutput` | string | `"symbol"` | 允許：symbol／digit | Shift+數字輸出符號或數字 |
| `syncFolder` | string | （未設定） | 風險鍵 | 同步資料夾路徑（空＝本機 Application Support） |
| `typewriterSoundEnabled` | bool | `false` |  | 打字機按鍵音（設定 → 介面；預設關） |
| `typewriterSoundVolume` | double | `0.7` | 範圍：0.0–1.0；依賴：typewriterSoundEnabled=True | 打字機音效音量（0–1，預設 0.7；系統靜音仍生效；設定 → 介面） |
| `visualEffects` | string | `"full"` | 允許：full／none | Liquid Glass 效果等級 |

