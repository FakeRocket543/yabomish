# 翻譯設定頁與文件對齊

日期：2026-12-30
分支：`main`
狀態：本報告隨本次翻譯設定頁變更一同 commit

## 範圍

把原本嵌在設定程式「輸入」分頁的系統翻譯設定（`translationTargetLanguage`）與自定義翻譯指令（`translationCustomCommands`）集中到獨立「翻譯」分頁，並對齊設定 API／skill／手冊／README／CHANGELOG 與網站手冊。

## 變更內容

### 設定程式 UI

- 新增 `YabomishPrefs/Sources/TranslationTab.swift`：
  - **系統翻譯**：目標語言 Picker（12 種常用語言）＋ `,,TR + Space` 使用方式提示。
  - **自定義翻譯指令**：沿用 `TranslationCommandsSection`；別名、常用語言／自訂 BCP-47 目標、驗證、覆蓋提示、存檔後 IM 自動重讀。
  - **指令後綴速查**：列出 `,,TR`、`,,TRtw`、`,,TRcn`、`,,TRen`、`,,TRja`、`,,TRko`、`,,TRfr`、`,,TRde`、`,,TRes`、`,,TRpt`、`,,TRvi`、`,,TRth`、`,,TRid`；後綴標籤由 `TranslationSupport.commandTarget`／`displayName` 解析，不另建重複規則。
- `PrefsPage.swift`：新增 `.translation = 13`（標題「翻譯」、icon `translate`、indigo），sidebar／View 選單順序為 輸入 → 翻譯 → 切換 → 模式提示 → 英數 → …；`availableInMinimal` 維持可用，所以 stable 與 nano 都有翻譯頁（full 14 頁／nano 10 頁）。
- `InputTab.swift`：移除原「系統翻譯」與 `TranslationCommandsSection` 區塊，避免兩份入口。
- `ContentView.swift`：搜尋索引四項搬至「翻譯」頁，標題與實際區段一致（「指令後綴速查」）。
- `HelpTab.swift`：新增無條件「翻譯」使用指引與 `,,TR` 命令列（nano Help 也可看到；`help.md` 仍只在 full 載入）。
- 其他頁面路徑字串更新：`CommaCommandDispatcher.swift` 未知目標提示、`CommaCommandHelp.swift`、`TranslationCommandsSection.swift` 註解。

### 文件／API 對齊

- `tools/gen_prefs_table.py` → 重新產生 `docs/settings-reference.md`、`docs/settings-schema.json`：兩個翻譯鍵描述標註「設定 → 翻譯」（仍為 86 鍵）。
- `skills/yabomish-settings/SKILL.md`：`translationTargetLanguage` 與 `translationCustomCommands` 的 UI 路徑改為「設定 → 翻譯」。
- `tools/variant-matrix.yaml`：system-translation 註記改為「設定→翻譯」。
- `README.md`：架構樹新增 `TranslationTab.swift`、設定頁摘要新增「翻譯」、頁數改 14／nano 10、`,,TR` 路徑改「設定 → 翻譯」、截圖表加入翻譯頁。
- `docs/usage.md`：`,,TR` 指令路徑改「設定 → 翻譯」，設定程式章節新增「翻譯」小節與截圖。
- `YabomishPrefs/Resources/help.md`：翻譯 FAQ 路徑改「設定 → 翻譯」，補「指令後綴速查」。
- `site/src/content/chapters/04-modes-and-commands.md`：路徑改「設定 → 翻譯」。
- `site/src/content/chapters/08-preferences.md`：新增 `## 8.2 翻譯`，原 8.2–8.13 依序改為 8.3–8.14；同步頁數 14、內部 8.x 交叉引用；`07-shortcuts-and-extensions.md` 的 AI 章節引用改 8.12。
- `site/src/pages/index.astro`：首頁「設定程式 14 頁面完整說明」。
- `CHANGELOG.md`：`[Unreleased]` 補翻譯設定頁、頁數與文件對齊說明。
- 截圖：新增 `docs/images/prefs-translation.webp`（同步副本至 `images/`、`site/public/images/`）。

## Subagent 與自我審查

### `TranslationSurfaceAudit`（read-only scout）

盤點所有翻譯設定與文件表面，發現並修正：

| 發現 | 處理 |
|---|---|
| `site/src/pages/index.astro` 首頁仍寫 13 頁 | 改 14 頁 |
| `prefs-translation.webp` 被 docs/site 引用但不存在 | 以實際建置版 App 截圖產生 webp，三處同步 |
| README 截圖表無翻譯頁 | 加入翻譯截圖，改為 輸入／翻譯／聯想 三欄 |
| 搜尋標題「翻譯指令後綴」與區段「指令後綴速查」不一致 | 搜尋索引改成「指令後綴速查」 |
| `HelpTab` 快捷鍵速查缺 `,,TR`，且 `help.md` 只在 full 顯示 | `HelpTab` 新增無條件翻譯 guide 與 `,,TR` 命令列 |

### `TranslationPageReview`（reviewer）

逐行 review 未 commit 差異與新檔案，回報 2 個具體問題與其餘項目無誤：

| 發現 | 處理 |
|---|---|
| 指令後綴速查用 `commandTarget(for:)` 未帶 `customCommands`，若使用者自訂別名覆蓋內建（例如 `{"en":"ja"}`）標籤仍顯示 English，與實際派送及頁面註解矛盾 | `quickSuffixLabel(_:customCommands:)` 與列／無障礙標籤改傳 `store.translationCustomCommands`；另以 `{"en":"ja"}` 啟動實測 `,,TRen` 顯示「日本語」 |
| `docs/usage.md` 新「翻譯」小節的語言後綴漏 `,,` 前綴（寫 `TRen` 而非 `,,TRen`） | 改為 `,,TRen`／`,,TRus`／`,,TRtw`／`,,TRcn`／`,,TRja` |

其餘確認無誤：MINIMAL 變體（14 頁 full／10 頁 nano、translation tag 13 與 `TranslationSupport` 在 nano 可用）、搜尋索引、HelpTab 無條件 guide、章節 8.1–8.14 順序與 8.5／8.9／8.12 交叉引用、三份截圖雜湊一致、schema 86 鍵與 matrix 38 rows。

## 視覺驗收

以實際建置的 `YabomishPrefs.app`／`YabomishNanoPrefs.app` 啟動，使用獨立 suite（不碰 stable 使用者設定）：

```bash
defaults write com.yabomish.audit.translation hasSeenWelcome -bool true
defaults write com.yabomish.audit.translation translationCustomCommands -string '{"hk":"zh-Hant","engb":"en-GB"}'
YabomishPrefs/YabomishPrefs.app/Contents/MacOS/YabomishPrefs \
  -prefsSuite com.yabomish.audit.translation -page 13
```

確認項目：

- sidebar 順序：輸入 → **翻譯** → 切換 → 模式提示 → 英數 → …；翻譯頁 tag 13 可正常開啟。
- 系統翻譯顯示「目標語言＝繁體中文」與使用方式；自定義指令載入 `engb → en-GB`（自訂語言代碼欄位）與 `hk → 繁體中文`，新增／儲存按鈕正常。
- 向下捲動可見「指令後綴速查」完整 13 列（`,,TR` 至 `,,TRid`），無截字、重疊或錯誤對齊。
- 另以 `{"en":"ja"}` 覆蓋設定啟動並捲到速查區：`,,TRen` 列顯示「日本語」，確認使用自訂別名優先於內建。
- `YabomishNanoPrefs.app` 同樣可開啟翻譯頁，sidebar 只有 10 頁（無聯想／詞庫／AI），自定義指令空狀態顯示「新增指令」與停用「儲存」。
- 截圖尺寸 1840×1264（與既有手冊截圖一致）：`docs/images/prefs-translation.webp`。

## 驗證

| 檢查 | 結果 |
|---|---|
| `./yabomish.sh test` | **870 passed, 0 failed**；`test_yabomishctl.py` 22 tests OK；`test_skill_workflow.py` 6 tests OK |
| `./yabomish.sh build full` | 成功（`20261230.1255.a0e182b`） |
| `./yabomish.sh build nano` | 成功（`20261230.1257.a0e182b`） |
| `bash YabomishIM/Tests/run_panel_e2e.sh` | **35 passed, 0 failed** |
| `cd site && npm run build` | 成功，13 pages |
| `python3 tools/gen_prefs_table.py --check` | 通過，86 鍵 |
| `ruby tools/check-variant-matrix.rb` | 38 rows，無漂移 |
| `python3 tools/yabomishctl.py schema --json` | 兩個翻譯鍵描述含「設定 → 翻譯」；`validate translationTargetLanguage=ja` 回 `valid` |
| CLI 設定 round-trip（隔離 domain） | `translationCustomCommands` set → get 讀回 → unset 通過 |
| `git diff --check`、`bash -n yabomish.sh tools/release.sh` | 通過 |

## 已知限制

1. 翻譯本身的行為與 API 未變；本次只搬 UI 位置、加後綴速查與文件對齊。
2. `help.md` 仍只在 full build 載入（含 AI／聯想等 full-only 內容）；nano 的 Help 以 `HelpTab` 無條件 guide 呈現翻譯等共用功能。
3. 視覺驗收以實際 App 啟動與截圖／捲動檢查為主，未新增自動化 UI 點擊測試（現有專案無 Prefs UI 測試 harness）。
4. `docs/settings-schema.json` 未新增 UI page 欄位；僅在既有 description 記錄頁面位置，避免破壞 schema API shape。
