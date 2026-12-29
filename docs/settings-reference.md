# Yabomish 設定參考（自動生成）

> **勿手改本檔** — 由 `tools/gen_prefs_table.py` 從 `YabomishIM/Sources/Prefs.swift`
> 與 `YabomishPrefs/Sources/PrefsStore.swift` 的 `forKey:` 字面值生成（鍵名／預設值以
> IM 的 `loadSnapshot()` 為權威）。改了 prefs 就重跑：`python3 tools/gen_prefs_table.py`

共 81 個鍵。**改完設定要讓 IM 收到廣播才即時生效**（見 SKILL.md）：
`defaults write <suite> <key> <value>` 不會通知 IM，需重啟 IM 或補發
`com.yabomish.prefsChanged` 分散式通知。

## AI

| 鍵 | 型別 | 預設 | 備註 |
|---|---|---|---|
| `aiAPIKey` | String | `""` |  |
| `aiAPIMode` | String | `"chat_completions"` |  |
| `aiBaseURL` | String | `"http:` |  |
| `aiCommand` | String | `"/usr/bin/fm respond {prompt}"` |  |
| `aiExtra` | String | `""` |  |
| `aiMode` | String | `"cli"` |  |
| `aiModel` | String | `""` |  |
| `aiSetupDone` | Bool | `false` | AI 精靈是否完成過（設定程式本地，IM 不讀） |

## Space 拇指提示

| 鍵 | 型別 | 預設 | 備註 |
|---|---|---|---|
| `spaceThumbHint` | Bool | `false` |  |
| `spaceThumbHintLeftColor` | String | `"#FF9500"` |  |
| `spaceThumbHintMode` | String | `"cursor"` |  |
| `spaceThumbHintOpacity` | Double | `0.35` |  |
| `spaceThumbHintRightColor` | String | `"#32ADE6"` |  |
| `spaceThumbHintSize` | Double | `8.0` |  |

## 候選窗

| 鍵 | 型別 | 預設 | 備註 |
|---|---|---|---|
| `composingCodeCase` | String | `"lower"` | 中文組字字碼顯示大小寫（lower=abc／upper=ABC；僅顯示，不影響查表） |
| `cursorHorizontal` | Bool | `false` |  |
| `fixedAlignment` | String | `"center"` |  |
| `fixedAlpha` | Double | `0.85` |  |
| `fixedAvoidance` | String | `"raise"` |  |
| `fixedAvoidanceGap` | Double | `8.0` |  |
| `fixedFontSize` | Double | `18.0` |  |
| `fixedYOffset` | Double | `8.0` |  |
| `panelPosition` | String | `"cursor"` |  |

## 同音字

| 鍵 | 型別 | 預設 | 備註 |
|---|---|---|---|
| `homophoneAutoExit` | Bool | `false` |  |
| `homophoneMultiReading` | Bool | `false` |  |

## 字級

| 鍵 | 型別 | 預設 | 備註 |
|---|---|---|---|
| `fontSize` | Double | `16.0` |  |

## 提示

| 鍵 | 型別 | 預設 | 備註 |
|---|---|---|---|
| `modeIndicatorBgOpacity` | Double | `0.85` | 右下狀態窗背景透明度（0.3–1.0，預設 0.85；只套底色，文字保持不透明） |
| `modeIndicatorFontSize` | Double | `13.0` | 右下狀態窗字級（10–24 pt，預設 13；只影響常駐右下狀態窗） |
| `modeIndicatorStyle` | String | `"off"` | 常駐模式指示器（off 預設／menubar／floating／both；選單列與右下狀態窗可複選；只顯示 Yabomish 內部模式，不改系統 Input Source 圖示） |
| `showActivateToast` | Bool | `true` | 模式提示統一總開關（模式切換／特殊模式進出／Caps Lock abc/ABC／切入提示；指令回饋與錯誤訊息不受影響） |
| `showCodeHint` | Bool | `false` |  |
| `toastFontSize` | Double | `36.0` |  |
| `toastFontStyle` | String | `"system"` |  |
| `toastOpacity` | Double | `1.0` |  |
| `toastStroke` | Bool | `false` |  |
| `toastStrokeColor` | String | `"#000000"` |  |
| `toastStrokeWidth` | Double | `1.0` |  |
| `toastTextColor` | String | `"#FFFFFF"` |  |

## 模式

| 鍵 | 型別 | 預設 | 備註 |
|---|---|---|---|
| `inputModePolicy` | String | `"remember"` |  |

## 繁簡

| 鍵 | 型別 | 預設 | 備註 |
|---|---|---|---|
| `outputSimplified` | Bool | `false` |  |
| `regionVariant` | String | `"tw"` |  |

## 聯想

| 鍵 | 型別 | 預設 | 備註 |
|---|---|---|---|
| `arrowNavigateSuggest` | Bool | `true` |  |
| `charSuggest` | Bool | `true` |  |
| `emojiFirst` | Bool | `true` |  |
| `fuzzyMatch` | Bool | `true` |  |
| `suggestEnabled` | Bool | `true` |  |
| `suggestLayerOrder` | [String] | `[]` | 聯想層完整順序（陣列） |
| `suggestPreselect` | Bool | `false` |  |
| `suggestStrategy` | String | `"general"` |  |
| `wordCorpus` | String | `"wiki"` |  |

## 英文

| 鍵 | 型別 | 預設 | 備註 |
|---|---|---|---|
| `engFontName` | String | `""` |  |
| `engPanelAlpha` | Double | `0` |  |
| `engTextColor` | String | `""` |  |
| `englishNextWord` | Bool | `true` |  |
| `englishPanelMode` | String | `"cursor"` |  |
| `englishStyleLinked` | Bool | `true` |  |
| `englishSuggest` | Bool | `true` |  |
| `englishToggleKey` | String | `"shift"` |  |

## 詞庫

| 鍵 | 型別 | 預設 | 備註 |
|---|---|---|---|
| `domainOrder` | [String] | `[]` | 專業詞庫排序（陣列） |

## 其他

| 鍵 | 型別 | 預設 | 備註 |
|---|---|---|---|
| `afmCandidateCount` | Int | `2` |  |
| `afmDisplayTimeout` | Double | `6.0` |  |
| `afmInEnglishMode` | Bool | `false` |  |
| `afmNextSentence` | Bool | `false` |  |
| `afmPauseSeconds` | Double | `1.2` |  |
| `afmSuggest` | Bool | `false` |  |
| `allowSecureInput` | Bool | `false` |  |
| `appearanceMode` | String | `"auto"` |  |
| `autoCommit` | Bool | `false` |  |
| `bigramSuggest` | ? | `（見程式碼）` | 已遷移（舊版聯想總開關） |
| `corpusVariant` | String | `"lite"` |  |
| `currentContext` | String | `（無預設）` | 路徑設定（可空） |
| `debugMode` | Bool | `false` |  |
| `emojiSuggest` | Bool | `true` |  |
| `hasSeenWelcome` | Bool | `false` | 精靈是否已看過（設定程式本地） |
| `highContrast` | Bool | `false` |  |
| `pendingInputMode` | ? | `（見程式碼）` | 內部：跨進程 pending 模式，讀後即移除 |
| `prefsSuite` | String | `""` | 內部：dev/nano 啟動參數指定 suite |
| `punctuationPairing` | Bool | `false` |  |
| `shiftDigitOutput` | String | `"symbol"` |  |
| `syncFolder` | String | `（無預設）` | 路徑設定（可空） |
| `visualEffects` | String | `"full"` |  |

