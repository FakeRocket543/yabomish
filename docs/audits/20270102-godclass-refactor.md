# 2027-01-02 報告：Godclass 拆分（第 1 優先）

## 目標
依先前審計（`GodClassAuditScout`）拆分三個最大 godclass：`InputEngine.swift`、`InputTab.swift`、`ShortcutTab.swift`，以行為不變為原則，降低單一檔案責任與後續功能膨脹風險。

## 拆分前後

| 原檔 | 拆分前 | 拆分後 | 新抽出檔案 |
|---|---:|---:|---|
| `YabomishIM/Sources/Shared/InputEngine.swift` | 1,016 行 | **789 行** | `InputEngineDelegate.swift`(62)、`WordQuickRuntime.swift`(83)、`InputEngine+HostAdapters.swift`(67)、`InputEngine+ModeForwarding.swift`(76) |
| `YabomishPrefs/Sources/InputTab.swift` | 658 行 | **180 行** | `WordQuickSettingsSection.swift`(423)、`PrefsFileImporter.swift`(104) |
| `YabomishPrefs/Sources/ShortcutTab.swift` | 724 行 | **330 行** | `ShortcutFileStore.swift`(272)、`ShortcutCorpusSearch.swift`(106)、`ShortcutTab+Corpus.swift`(103)、`PrefsBinaryReader.swift`(15) |

（原審計時 InputEngine 942 行；後續 #95 補碼功能加入後為 1,016 行。）

## 邊界與行為保持

### InputEngine
- `InputEngineDelegate.swift`：protocol＋預設 no-op 實作獨立（原本無狀態）。
- `WordQuickRuntime.swift`：封裝 word-quick 的 table／enabled／signature 狀態、檔案簽章、mode set/reload 過渡（disable／clear／cache／activate／install）與 hasPrefix／extendsOrCompletes／candidates 查詢；呼叫端仍持有 `InputEngine` 的 `sync` 鎖，不新增鎖。
- `InputEngine+HostAdapters.swift`：`ReverseLookupModeHost`／`CommaCommandHost` 兩組 conformance extension。
- `InputEngine+ModeForwarding.swift`：`adoptComposingCode`、`exitZhuyin/PinyinMode`、Pinyin 與 Zhuyin forwarding wrappers。
- 原本 file-scope `private` 的共享狀態/通知改為 module-internal（供跨檔 extension 存取）；未改變 lock 範圍、notification 順序或公開 API。
- `reloadWordQuick(enabled:tablePath:)` 保持：關閉時 disable＋signature 清除＋reset；缺檔/壞表／空表 disable＋reset；簽章快取命中且已啟用不 reset；從停用狀態激活快取或載入新表時 reset composing。

### InputTab
- `WordQuickSettingsSection.swift`：持有 word-quick 全部狀態、`SettingsSection("蝦米詞快拼（實驗）")` UI、`.sheet` build sheet、獨立 `.alert`、store.generation 刷新、header 解析/過期檢查、pattern draft 驗證/快速帶入、table import/reload；`InputTab` 透過 `WordQuickSettingsSection(store: store)` 嵌入。
- `PrefsFileImporter.swift`：file-scope `ImportResult`、`sharedDir`/`formatBytes`/`cinSize`，以及 CIN/擴充表 import（`.cin` 與 `tables/` 路由、64KB `%chardef` sniff、atomic replace、移除 `liu.bin`、reloadTables 通知、驗證訊息）。
- `InputTab` 保留 CIN import UI/state、inputOptions/binding、Shift-digit、PinnedOrder/LookupHistory 與 CIN alert。

### ShortcutTab
- `ShortcutFileStore.swift`：commandsDataDir/tablesDir/filePath、load/save（註解與空白行保留、atomic write、`com.yabomish.reloadTables`）、CIN/bin parser 與 mtime cache、命令鍵/快捷碼查詢、import parse/classify/export。
- `ShortcutCorpusSearch.swift`（全檔 `#if !MINIMAL`）：`CorpusHit`、WBMM 查詢、NLTokenizer 分詞、CSV 產生。
- `ShortcutTab+Corpus.swift`（`#if !MINIMAL`）：詞庫查詢 UI 子視圖，保留 accessibility id `corpusSegmentationPreview` 與分詞預覽。
- `PrefsBinaryReader.swift`：共用 little-endian u32/u16 讀取器。
- `AITab+Package.swift`／`AITab+Preset.swift` 呼叫端改用 `ShortcutFileStore.cinCodesIfAvailable()`／`ShortcutFileStore.shortcutCodesOnDisk()`。

## 驗證
- Subagents：`SplitInputTab`、`SplitShortcutTab` 各自完成獨立 Prefs 切片；`GodClassRefactorReviewer` 進行回歸 review（findings 見下）。
- `./yabomish.sh test`（InputEngine 拆分後）：**1251 passed, 0 failed**。
- `./yabomish.sh build full`、`./yabomish.sh build nano`：成功（full 110M、nano 2.7M）；MINIMAL 全檔 guard 檔案正常編入。
- Prefs UI e2e（重建 full Prefs app、隔離 suite）：
  - Input 頁：`生成詞碼表…`、`啟用蝦米詞快拼`、`4字補碼 HHHHT`、`3字補碼 HHHT` 存在；按補碼 link 後 prefs 值為 `HHHHT`／`HHHT`。
  - Shortcut 頁：詞庫查詢／新增快捷碼／已建立存在；以 AX focus 輸入「台北車站附近牛肉麵」後出現 `斷詞預覽：台北、車站、附近、牛肉麵`（NLTokenizer 分詞預覽保持）。
- `ruby tools/check-variant-matrix.rb`、`python3 tools/gen_prefs_table.py --check`、`bash -n yabomish.sh tools/release.sh`、`git diff --check`：通過。

## Reviewer 修正
- `GodClassRefactorReviewer` 逐檔對照 `HEAD` 靜態審查：Verdict **correct**、Findings **none**（無 P1/P2/P3 regression）；確認 InputEngine 拆分後 lock 範圍／cache-hit 不 reset／activation-load reset 等語意一致，Prefs 三個切片保留 UI/alert/import/export/comment preservation/cache 與 AITab 呼叫端，full/min 來源收錄完整。

## 已知限制／後續
- `InputEngine` 仍約 789 行：核心按鍵流程、commit/AFM/snippet 管線保留在單檔；其中含 `#if !MINIMAL` guarded code，拆出需同步更新 `tools/variant-matrix.yaml`，故本輪不動以降低風險。
- 其他 runner-up（`ClipboardActionCoordinators`、`ModeIndicatorUI`、`InputKeyRouter`、`WikiCorpus`、`CommaCommandRunner`）可作為下一輪。
