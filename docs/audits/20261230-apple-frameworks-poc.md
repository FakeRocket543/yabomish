# Apple 原生框架整合可行性與 PoC 報告（issue #65）

日期：2026-12-30

環境：macOS 27.3.1（26C91）、Xcode 27.3（27C47）、Swift 6.4.4、arm64。

## 摘要

以「官方、本地、離線、預設關閉」為原則評估 10 項 Apple 框架整合。本輪先驗證兩個最符合 Yabomish 現有架構的方向並完成 PoC：

1. **Translation 系統翻譯**：可行性高，已用 `Translation.framework` 實測 zh↔en/ja/fr 等語言，品質與延遲可接受；適合做 `,,TR`（剪貼簿翻譯）的後續正式設計。
2. **App Intents／Shortcuts**：可行，已把 `ToggleYabomishAFMIntent`（無參數切換）與 `SetYabomishAFMIntent`（明確開／關）加進 `YabomishPrefs`，接上 raw `swiftc` 建置流程產生 `Metadata.appintents`，並用 Developer ID 簽章後確認 Shortcuts 索引到 action。

其餘項目：Vision OCR 可後續做；Foundation Models 擴充適合沿用既有 AI 流程；NaturalLanguage NLTagger 對中文效果不足；Writing Tools 沒有 headless API；Speech 需要 TCC 權限與音訊擷取；iCloud 目前缺 entitlement／provisioning；Core ML 缺訓練資料與管線。

相關 issue：https://github.com/FakeRocket543/yabomish/issues/65

## 可行性矩陣

| 項目 | 判定 | 實測／限制 |
|---|---|---|
| Translation | **可行，優先** | `LanguageAvailability.supportedLanguages` 47 語言（本機）；zh-Hant→en/ja/fr/th/ko/vi/de/ar/he/hi/uk/pl/tr/ru/id/pt-BR 等皆 `installed`。`TranslationSession` 翻譯成功，句子約 330–940ms；460 字約 7.6s。 |
| App Intents／Shortcuts | **可行，優先** | `AppIntent` + `AppShortcutsProvider` 編譯成功；`appintentsmetadataprocessor` 產生 `Contents/Resources/Metadata.appintents`；Developer ID 簽章後 indexed，Shortcuts ToolKit DB 出現 action。ad-hoc 簽章會被 linkd 拒絕。 |
| Foundation Models 再擴 | 可行，中優先 | 現有 macOS 26+ `FoundationModels` 可用；摘要 probe 1.85s 成功（受 max tokens 截斷）。與 `,,AI`／preset／AFM 重疊，建議先複用既有流程。 |
| NaturalLanguage NLTagger | **不建議（中文）** | 中文 probe 的 POS 幾乎全 `OtherWord`、NER 全 `Other`；英文 POS 尚可。現有 `NLLanguageRecognizer` 已用於 `,,VA`，AFM 語言 POC 也無淨改善。 |
| Writing Tools | 可行但成本高 | `NSTextView.writingToolsBehavior`、`NSResponder.showWritingTools(_:)`、`NSWritingToolsCoordinator` 皆 macOS 15.2+；沒有 headless 改寫 API，需要可編輯 `NSTextView` 與系統 UI，會另開面板，不適合當 inline `,,RW`。 |
| Core ML | 技術可行，缺資料 | 需要標註資料、特徵與評估集；目前沒有，先不列 PoC。 |
| Speech | 可行但 TCC 成本高 | `SFSpeechRecognizer.supportedLocales()` 63 個；zh-TW／en-US `supportsOnDeviceRecognition=true`，ja-JP false；需麥克風與語音辨識權限與音訊擷取 UI。 |
| Vision OCR | 可行，可後續 | `VNRecognizeTextRequest` 成功辨識繁中／英文測試圖；冷啟動 14.07s，暖機 53–58ms。需新增圖片剪貼簿讀取與 OCR UX。 |
| iCloud 同步 | 目前受阻 | `NSUbiquitousKeyValueStore.synchronize()=false`、讀回 nil；現有簽章無 entitlements，需 Apple Developer iCloud container／provisioning。現有 `syncFolder`（iCloud Drive／Dropbox）已可用。 |
| Accessibility | 可增量改善 | 現有 tooltip／無障礙標籤；VoiceOver 朗讀與語音提示需人工 VoiceOver 驗證，無重大技術門檻。 |

## PoC A：Translation

### 實作

- 檔案：`tools/poc/translation_poc.swift`、`tools/poc/run_translation_poc.sh`
- 故意**不接入 YabomishIM runtime**；用途是驗證 SDK／語言包／延遲／錯誤路徑，再做正式 `,,TR` 設計。
- 編譯目標 `$(uname -m)-apple-macos14.0`；`#available(macOS 26.0, *)` 保護 macOS 26+ 的 `TranslationSession(installedSource:target:)`。
- `otool -l` 確認 `Translation.framework` 為 **`LC_LOAD_WEAK_DYLIB`**（`otool -L` 顯示 weak），macOS 14/15 啟動不會因缺少 framework 崩潰；實際執行仍要求 macOS 26 的 headless API。
- 契約：
  - `--text` 與 `--clipboard` 互斥；`--target` 必填；`--source auto|<lang>`；`--json`；`--timeout <秒>`（預設 30，套用於 `session.translate()`，不含先前的 availability／isReady 檢查）；`--self-test` 不可與其他參數混用。
  - 語言標籤正規化：`zh-TW`→`zh-Hant`、`zh-CN`→`zh-Hans`；拒絕裸 `zh`、空白與非法字元。
  - 自動偵測使用 `NLLanguageRecognizer.languageHypotheses`：中文繁簡合併信心、需 confidence ≥ 0.7 且 margin ≥ 0.2；否則回 `ambiguous`（exit 6）。
  - 輸入只含數字／標點／emoji 時拒絕（exit 5）。
  - 不自動下載語言包：`.supported` 回 `notInstalled`（exit 4）；`.unsupported` 回 exit 3。
  - `--clipboard` 在主執行緒讀取 `NSPasteboard`，不修改剪貼簿。
  - 正常模式 stdout 只輸出目標文字（無多餘換行），診斷／metadata 走 stderr；`--json` 成功與失敗（含參數錯誤）都輸出單一 JSON 物件。

### 實測

| 輸入 | 方向 | 輸出（節錄） | 延遲 |
|---|---|---|---|
| `今天天氣很好，我們去公園散步。` | zh-Hant→en | `The weather is nice today, so we went for a walk in the park.` | 約 330–940ms |
| 同上 | zh-Hant→ja | `今日は天気がとても良く、私たちは公園で散歩に行きました。` | 約 400–500ms |
| 同上 | zh-Hant→fr | `Il fait très beau aujourd'hui, nous allons nous promener au parc.` | 約 440–540ms |
| `今天天气很好，我们去公园散步。` | zh-Hans→en | `The weather is nice today, so we went for a walk in the park.` | 約 390–430ms |
| `Hello, how are you today?` | en→zh-Hant | `你好，你今天過得怎麼樣？` | 約 400–610ms |

效能 probe（`TranslationSession.translate`，同機）：

| 長度 | 延遲 |
|---|---|
| 2 字 | 638ms |
| 15 字 | 333ms |
| 40 字 | 569ms |
| 460 字 | 7641ms |

`--self-test`：**15 passed, 0 skipped, 0 failed**（翻譯 5 組、auto 偵測 5 組（含模糊守衛）、輸入／標籤正規化 5 組）。

其他驗證：

- `--clipboard --target ja --json` 成功，且執行後剪貼簿內容不變。
- 錯誤路徑：空輸入／無字母 exit 5；不支援語言對 exit 3；模糊來源 exit 6；參數衝突或相同語言 exit 2；`--timeout 0.01` exit 7 `timeout`；`--json` 參數錯誤也輸出 JSON。
- 未驗證：macOS 14/15 實際機器執行（本機只有 macOS 27）；語言包下載流程（headless PoC 刻意不下載，正式功能若要下載需改用 SwiftUI `.translationTask` 或引導使用者到系統設定）。

### 正式化注意事項（尚未實作）

- `,,TR` 需要決定目標語言政策（固定設定／`--target` 或 UI 選單）；目前 PoC 不做產品決策。
- 正式接入時需在 `InputEngine` 加入 `tr` 分支並同步 `CommaCommandRunner.reservedCodes`／`AIConfigValidation.reservedCodes`、說明文件。
- 非同步結果需有 generation + active client 檢查（比照 `,,AI`）；完成後透過 `engineDidPasteText` 替換目前選取／插入，若 PostEvent 權限不足則 fallback `insertViaClient`；不要改寫使用者剪貼簿快照。
- 長文字（>數百字）延遲可達數秒，建議分段或 async 不阻塞主執行緒，並考慮長度上限提示（不可靜默截斷）。

## PoC B：App Intents／Shortcuts

### 實作

- `YabomishPrefs/Sources/YabomishIntents.swift`（`#if !MINIMAL`）：
  - `SetYabomishAFMIntent`：參數 `enabled: Bool`（標題「啟用」，預設 `false`），寫入 `afmSuggest` 並廣播 `com.yabomish.prefsChanged`（`deliverImmediately: true`）；供 Shortcuts 自動化明確設定開／關。
  - `ToggleYabomishAFMIntent`：無參數，切換目前 `afmSuggest`；供 AppShortcut／Siri 短語使用（避免未綁定參數）。
  - `YabomishShortcuts: AppShortcutsProvider`：phrases「用 ${applicationName} 切換 AFM 補句」、「用 ${applicationName} 開關 AFM」，shortTitle「切換 AFM 補句」。（metadata processor 要求每個 App Shortcut 短語含 `${applicationName}`；不能寫死「Yabomish」。）
  - suite 解析：`UserDefaults.standard.string(forKey: "prefsSuite") ?? stable suite`（與 `PrefsStore` 一致）。
- `tools/appintents_metadata.sh`：
  - 以 `swiftc -frontend -typecheck -primary-file ... -emit-const-values-path` + `-const-gather-protocols-file`（JSON `["AppIntent","AppShortcutsProvider",...]`）抽取 const values。
  - 執行 `appintentsmetadataprocessor`，帶 `--compile-time-extraction`、`--deployment-aware-processing`、`--no-app-shortcuts-localization`、`--bundle-identifier`；輸出 `$app/Contents/Resources/Metadata.appintents`。
  - 需在 `codesign` 前產生（metadata 會被簽章封入 Resources）。
- `yabomish.sh` `build_prefs`：非 `MINIMAL` 建置呼叫 helper，失敗只警告（CLT-only 環境可續建）；dev/nano wrapper 複製 Resources 後刪除 `Metadata.appintents`，只由 stable `com.yabomish.prefs` 提供 action。
- `tools/release.sh` `build_prefs`：stable 建置要求 metadata 成功且包含 `YabomishAFMIntent`，否則 abort；nano 跳過；nano wrapper 清除 metadata。

### 實測

- `./yabomish.sh build full`：成功；metadata 寫入 `YabomishPrefs/YabomishPrefs.app/Contents/Resources/Metadata.appintents`。
- `NO_DMG=1 YABOMISH_ARCH=arm64 ./tools/release.sh`：成功完成 build → metadata → installer → Developer ID sign → zip；`YabomishPrefs.app` 與 installer 內嵌的 `YabomishPrefs.app` 都含 `YabomishAFMIntent` action，`codesign --verify --deep --strict` 通過；Identifier `com.yabomish.prefs`、TeamIdentifier `2SYA986D7H`。
- `extract.actionsdata` 檢查：
  - actions：`ToggleYabomishAFMIntent`（無參數）、`SetYabomishAFMIntent`（參數 `enabled`「啟用」）。
  - `autoShortcuts`：`ToggleYabomishAFMIntent`，phrases 2 條、shortTitle「切換 AFM 補句」、systemImageName `text.bubble`。
- Shortcuts 索引 e2e：
  - 把建置產物暫時複製到 `~/Applications/YabomishPrefsPoC.app`，改用 bundle ID `com.yabomish.prefs.poc` 並以 Developer ID 重簽，註冊並啟動。
  - `linkd` 日誌：`Inserting canonical bundle` → `Interpolating AppShortcuts` → `Accepting [pid]:com.yabomish.prefs.poc`。
  - Shortcuts ToolKit SQLite：`ContainerMetadata` 有 `com.yabomish.prefs.poc`；`Tools` 有 `com.yabomish.prefs.poc.ToggleYabomishAFMIntent`（`zh_TW`＝`切換 Yabomish AFM 補句`）與 `com.yabomish.prefs.poc.SetYabomishAFMIntent`（`zh_TW`＝`設定 Yabomish AFM 補句`）；`Parameters` 有 `enabled`＝`啟用`。
  - 測試完成的暫存 app 已移除；原始 stable `/Applications/YabomishPrefs.app` 未覆蓋。
- AppIntent 邏輯：以隔離 suite 編譯測試呼叫 `SetYabomishAFMIntent(enabled:true/false)` 與 `ToggleYabomishAFMIntent()` 的 `perform()`，確認 `afmSuggest` 寫入／切換正確；未修改使用者 stable suite（測試後 stable `afmSuggest` 維持原本的 `1`）。
- 其他 probe：
  - ad-hoc 簽章的 probe app 被 linkd 拒絕（`Unable to get teamId`）；Developer ID 簽章才可索引。
  - `/tmp` 下的 app 無法建立 LaunchServices application record（`-10814`）；需放 `~/Applications` 或 `/Applications` 並啟動／註冊。
  - AppShortcut 使用無參數 `ToggleYabomishAFMIntent`；`SetYabomishAFMIntent` 的 Bool 參數加上預設值，避免 `SetYabomishAFMIntent()` 未綁定參數時 trap（self-review 發現並修正）。
  - `./yabomish.sh build nano` 成功，nano prefs wrapper 無 `Metadata.appintents`。

### 限制與風險（後續正式化前要解）

1. **執行 AppIntent 會啟動偏好設定 app**：`YabomishPrefs` 啟動即建立視窗（`main.swift` `makeKeyAndOrderFront`）；即使是 `openAppWhenRun=false`，Shortcuts 執行 action 仍可能顯示設定窗。正式版應考慮把 AppIntents 放進獨立 extension/agent，或在 intent launch 時跳過視窗建立。
2. **尚未從 Shortcuts UI 實際執行 action**：本輪驗證到 metadata、linkd 索引、ToolKit DB 與 intent `perform()` 邏輯；尚未用 Shortcuts app 建捷徑並實際跑一次（需要 UI 操作）。`appintentsnltrainingprocessor` 也未跑，Siri 短語匹配未驗證；Shortcuts action 列表與自動化應可用。
3. dev/nano wrapper 刻意不暴露 action；目前只服務 stable suite。若未來要暴露，需處理 bundle ID／suite 對應與重複 action。
4. AppIntent 的 const-values 抽取目前只 typecheck `YabomishIntents.swift`；若未來 intent 需要引用其他 prefs 型別，需把對應來源加入 typecheck 與 source list。
5. 原始 `yabomish.sh` 在無 Developer ID 時仍會退回 ad-hoc；此情況下 Shortcuts 不會索引 action（但 build 仍成功）。

### 正式化建議

- 先做 **Translation `,,TR`**（設定／快捷鍵選目標語言，或先支援 en/ja/fr 三個指令），因為核心框架與品質已驗證。
- App Intents 第二階段：先決定「靜默背景執行」的宿主方式（App Intents extension / helper），再新增 toggle AFM、模式指示器開關、套用設定 profile 等 action；把 Shortcuts 實際執行加入 e2e。
- Vision OCR 可作為下一個低風險 PoC（處理圖片剪貼簿、OCR 後接繁簡／台灣用語）；Foundation Models 可在既有 `,,AI`／preset 上擴充摘要／改寫，不新增平行設定；Speech／Writing Tools／iCloud／Core ML 暫緩。

## 其他框架 probe 原始數據

### NaturalLanguage NLTagger

測試句：`今天我去台北車站附近的那家咖啡廳，跟王小明討論怎麼改善嘸蝦米輸入法的聯想功能。`
輸出：所有詞 `OtherWord`／`Other`；英文句部分詞有 `Noun`／`Adjective`，但中文 NER 全 `Other`。不建議用於中文聯想排序或實體加權。

### Foundation Models

`SystemLanguageModel.default.availability = available`；摘要請求（約 60 字中文、`maximumResponseTokens: 40`）耗時 1.85s，輸出被 token 上限截斷。功能可用但與現有 AFM／`,,AI` 路徑重疊。

### Speech

`SFSpeechRecognizer.authorizationStatus() = 0`（notDetermined，未觸發權限彈窗）；supportedLocales 63；`zh-TW`、`zh-Hant-TW`、`en-US`：`available=true, supportsOnDeviceRecognition=true`；`ja-JP`：`onDevice=false`。

### Vision

`VNRecognizeTextRequest`（accurate，zh-Hant/en-US）對生成測試圖輸出 `["Apple Vision OCR test 123台灣"]`；冷啟動 14,072ms，暖機 58ms／53ms。

### iCloud

`FileManager.default.ubiquityIdentityToken` 存在，但 `NSUbiquitousKeyValueStore.default.synchronize() = false`、寫入後讀回 `nil`；現有 app `codesign -d --entitlements` 為空。現有 `syncFolder` 以使用者選擇的 iCloud Drive／Dropbox 路徑同步字頻，已是低維護替代方案。

## 驗證紀錄（最後一次修改後）

| 檢查 | 結果 |
|---|---|
| `tools/poc/run_translation_poc.sh --self-test` | **15 passed, 0 skipped, 0 failed** |
| Translation PoC 編譯（arm64-apple-macos14.0） | 成功；`otool -L` / `otool -l` 確認 Translation 為 weak link |
| `./yabomish.sh test` | **751 passed, 0 failed**；`test_yabomishctl.py` 22 tests OK；`test_skill_workflow.py` 6 tests OK |
| `./yabomish.sh build full` | 成功；metadata 產生並簽章 |
| `./yabomish.sh build nano` | 成功；nano metadata 不產生 |
| `NO_DMG=1 YABOMISH_ARCH=arm64 ./tools/release.sh` | 成功；installer 內嵌 prefs app metadata 完整、簽章驗證通過 |
| `bash -n`（yabomish.sh、release.sh、appintents_metadata.sh、run_translation_poc.sh） | 通過 |
| `git diff --check` | 通過 |
| AppIntent perform（隔離 suite：Toggle 與 Set） | `intent perform ok` |
| Shortcuts indexing（Developer ID、`~/Applications`） | ToolKit DB 出現 action／parameter；linkd log 完成 interpolation |

## 變更檔案（本輪，尚未 commit／push）

- 新增 `YabomishPrefs/Sources/YabomishIntents.swift`
- 新增 `tools/appintents_metadata.sh`
- 新增 `tools/poc/translation_poc.swift`、`tools/poc/run_translation_poc.sh`
- 修改 `yabomish.sh`、`tools/release.sh`
- 新增本報告 `docs/audits/20261230-apple-frameworks-poc.md`
