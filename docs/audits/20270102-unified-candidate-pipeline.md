# 2027-01-02 #84 統一候選排序（Candidate Pipeline）報告

## 實作摘要
- 新增 `YabomishIM/Sources/Shared/CandidatePipeline.swift`：
  - `CandidateItem`（type key／kind／text/display／payload／tier／source order）、`CandidateKind`、`CandidateTier`、`CandidateResolver.resolve(...)`。
  - 明示 tier 排序（不相容分數不合併）：
    1. `userShortcut`：`user_shortcuts.txt`、`user_snippets.json`、使用者 `commands.json` 文字項目。
    2. `builtinSnippet`：內建/plugin snippets。
    3. `pinned`：跨 provider 單一 pin 層，typed key `char:<text>`／`word:<text>`；保留明確 pin 順序；不得越過 Tier 1/2；snippet pin key 忽略；舊純字串 pin／`freq.db` pinnedChars 讀取時正規化為 `char:`。
    4. `cinExact`：保留 `CandidateRanker` 的學習／上下文／字頻／領域／地區排序。
    5. `wordQuick`：保留 table + personal 重排順序；CIN 精確字與未 pin word 同碼時 CIN 在前；pin word 可跨層領先 CIN；只有實際詞快拼精確候選。
    6. `fuzzyCIN`：只在 exact CIN 與 word quick 皆空時產生。
  - 同層 display 去重保 CIN 優先；pinned duplicate word 可取得身份；建議/聯想圖層未動、仍與 exact 分離。
- `InputEngine` 整合：
  - `_refreshCandidates` 產生單一 resolved list；`_currentCandidates` 為 display 投影，`_currentItems` 保留 payload/kind/tier。
  - 移除 `_currentSnippet` index-0 hack 與 word quick/snippet 直接 append。
  - Space、VRSF（v/b/n/m/數字 1–4 → 最終合併清單 index 2–5）、數字選字、方向鍵／滑鼠 `selectCandidate`、auto-commit、overflow 全依 resolved payload commit：snippet/shortcut expansion vs char/word/fuzzy text。
  - PIN 模式接受 CIN＋word-quick provider 候選，確認時映射 display text 回 typed key。
  - `CandidateSnippetProviding` 注入 seam；`UserSnippets` 保留舊 API（`expansion`／`display`／`hasPrefix`）並區分來源。
  - `FreqTracker` 加 `pinnedKeys(forCode:)`／`pin(code:keys:)`；`CandidateRanker`/`FreqTracker` 可 `applyPins:false` 交由 resolver 統一排序。
- 測試：`YabomishIM/Tests/test_candidate_collision_matrix.swift`（5 tests）覆蓋 resolver matrix、snippet provenance、engine VRSF/payloads、跨 provider pin、PIN-mode word pin、fuzzy suppression；`Tests/main.swift` 註冊。

## Reviewer #2 findings 修正（Reviewer84）
- **P0 typed pin persistence**：`FreqStore` 改 versioned JSON `k1:[...]` 編碼（`encodePinnedKeys`／`decodePinnedKeys`），舊裸字元列 fallback `Array(raw)` 正規化為 `char:`；SQLite reload 後 `word:詞乙`／`char:字` 順序完整保留。
- **P2 conversion pin matching**：`_refreshCandidates` 新增 `_modeNormalizedPinKeys`，`.ts`／`.st` 時把 `char:` pin 經 `t2s`／`s2t` 正規化，raw `體` pin 可匹配轉換後 `体`；新增 `CINTable.setCharMapsForTesting` 測試鉤。
- **P2 PIN mode kind**：`_pinPickedKeys` 在選取當下記錄 typed key（不再靠確認時重查可能已變的 `_currentItems`）；後續輸入／backspace／cancel 同步維護，確認時用 recorded keys。
- **P2 conflict warnings**：新增 `ShortcutWordQuickConflicts` 讀 `word_quick.tsv` code 欄（bounded）；ShortcutTab 新增/載入提示「與詞快拼同碼（快捷碼優先、不阻擋）」；WordQuickBuildSheet 生成後顯示既有快捷碼同碼警告；不阻擋合法快捷碼。
- **P3 tests**：新增 `testCandidateCollisionMatrixPersistenceConversionAndWarnings`（SQLite reload round-trip、legacy decode、`.ts` pin 匹配、PIN mode 中途改碼保留 word kind、conflict helper）。

## 驗證
- `./yabomish.sh test`：**Swift 1664 passed, 0 failed**（reviewer findings 修正後；含 Python 22+7+7/41 tests 全綠）。
- Settings CLI 22 tests、personal generator 7 tests 通過（更新 skill-workflow schema 103 鍵後全套 exit 0）。
- Full／nano／dev build：全部成功（與 #107/#109 一起重建）。

## 尚未完成／後續
- 快捷碼與 word quick 同碼提示已接線（non-blocking）；匯入快捷碼流程仍以既有阻擋規則處理，不阻擋既有合法快捷碼。
- 舊 pin DB 列為讀取時 lazy 正規化，下一次 pin 儲存時才改寫 typed key。
- `sourceScore` 反映 provider 順序；`learnedScore` 保留欄位但為 0（學習/上下文/個人 boost 已烘進 provider 排序，無獨立 per-candidate score API）。
- Reviewer `Reviewer84` findings 全部處理（見上）。
