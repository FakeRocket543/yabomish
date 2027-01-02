# 2027-01-02 Godclass 重新盤點與 InputEngine Phase 1 拆分

## 背景
- PR #104 曾拆分 InputEngine（原 1016 行）與 Prefs；`docs/audits/20270102-godclass-refactor.md` 的 789 行等數字已過時（後續 #115–#118、#95/#97 等新增功能）。
- 使用者新優先事項：重新分析是否仍有 godclass，並開始拆分（subagent → self review → tests/build → live e2e → MD report → PR merge）。

## 盤點（scout `GodClassAuditScout2`；唯讀）
目前最大／最耦合檔案：

| 排名 | 檔案 | 行數 | 主要責任 | 建議 |
|---:|---|---:|---|---|
| 1 | `YabomishIM/Sources/Shared/InputEngine.swift` | 899（拆分前） | 組字狀態機、7 模式、PIN、`,,` bridge、候選排序、commit→freq/AFM/suggest/proofread | **先做 Phase 1**（本 PR） |
| 2 | `YabomishIM/Sources/CINTable.swift` | 734 | `NSLock` 保護 mmap .bin／CIN overlay／reverse caches／metadata／lookup | 次波：抽 `CINBinaryIndex` + `CINTextParser` |
| 3 | `YabomishIM/Sources/Shared/WikiCorpus.swift` | 687 | 6 種 corpus 格式載入／查詢、domain 順序 | 次波：抽 `CorpusBinaryReader` |
| 4 | `YabomishIM/Sources/ClipboardActionCoordinators.swift` | 549 | translation + OCR 兩個 independent coordinators 同檔 | Quick-win 機械拆分 |
| 5 | `YabomishIM/Sources/Shared/CommaCommandRunner.swift` | 542 | 命令 registry、JSON reload、Keychain policy、執行/網路 | 次波拆 execution |
| 6 | `YabomishIM/Sources/InputKeyRouter.swift` | 533 | NSEvent routing／flags／zhuyin／pinyin | 延後（需 host protocol 重設與測試） |
| 7 | `YabomishIM/Sources/Shared/ReverseLookupModes.swift` | 492 | zhuyin／pinyin／same-sound 三模式同 class | 第二波依模式拆 |
| 8 | `YabomishIM/Sources/Shared/WordQuickGenerator.swift` | 580 | 設定/結果型別、216 行 generate、loader、code builder | 純演算法拆分（Shared；需同步 Prefs source whitelist） |
| 9 | `YabomishIM/Sources/ModeIndicatorUI.swift` | 483 | view／art／panel／controller 四 type 同檔 | 機械拆分 |
| 10 | `YabomishPrefs/Sources/HelpTab.swift` | 535 | inline help 內容＋mini-markdown renderer | 低風險檔案拆分 |

已拆家族（不重複列 godclass）：CandidatePanel 6 檔、YabomishInputController 7 檔、FreqTracker storage/sync、PrefsStore domains、InputEngine 已有 HostAdapters/ModeForwarding/Delegate/WordQuickRuntime。

## 本 PR：InputEngine Phase 1（WordQuick／候選組裝）
- 新增 `YabomishIM/Sources/Shared/InputEngine+Candidates.swift`（171 行，`extension InputEngine`）。
- `InputEngine.swift`：**899 → 734 行**（-165）。
- 搬移內容（行為、簽名、鎖範圍、`#if !MINIMAL` 分支原樣保留）：
  - WordQuick lifecycle：`setWordQuickMode`、`resetWordQuickComposingLocked`、`reloadWordQuickFromPrefs`、`reloadWordQuick`。
  - 候選組裝：`_canExtendCode`、`_isSnippetPrefixOrExpansion`、`_hasExactCandidatesLocked`、`_wordQuickHasPrefix`、`_wordQuickExtendsOrCompletes`、`_wordQuickCandidates`、`_appendWordQuick`、`_refreshCandidates`、`_appendSnippetIfNeeded`。
- 封裝調整：
  - `ranker` 改 internal（extension 內 `_refreshCandidates` 直接使用）。
  - `_lastCommitted` 維持 `private`；extension 改用既有唯讀 `_lastCommittedText`（reviewer finding 修正）。
  - 其他被主檔呼叫的 helper 改 internal；只在 extension 用的 helper 維持 private。
- `tools/variant-matrix.yaml`：
  - `core-input` compile_unit 補 `Shared/InputEngine.swift`、`Shared/InputEngine+Candidates.swift`（修正原本裸檔名無法被 checker 解析的問題）。
  - `snippets` compile_unit 補 `Shared/InputEngine+Candidates.swift`，涵蓋 `#if !MINIMAL` 站點。
- 本輪未搬 commit tail、AFM tail、ReverseLookupModes、CommaCommandRunner；Phase 2 建議抽 `InputEngine+Commit.swift`（`~_outputText`、record/AFM/commit/proof 約 150–170 行，core 可到 ~550）。

## 驗證
- Subagent：`GodClassAuditScout2`（盤點）、`InputEngineCandidatesSplit`（實作）、`InputEngineSplitReviewer`（review；findings：matrix 路徑與 `_lastCommitted` 封裝，均已修正）。
- `./yabomish.sh test`：**1502 passed, 0 failed**。
- `./yabomish.sh build full`／`build nano`：成功。
- `YABOMISH_DEV=1 ./yabomish.sh build full` + `YABOMISH_DEV=1 ./yabomish.sh install`：成功，dev `0.6.1-beta-dev.20270102.1629.31e896e`（含本 split working tree）。
- `ruby tools/check-variant-matrix.rb`：✅ 無漂移（38 rows）；`git diff --check` 乾淨。
- Live e2e：dev 重裝後嘗試以 `/tmp/e2e_live` + `/tmp/typekeys` 測 `aaama `；使用者期間切到 System Settings 造成焦點被搶（e2e log 顯示 ACTIVE 中斷、只輸入到 `ama `），故本輪 split 的 live e2e 未能成功完成；split 行為等價由 1502 tests＋full/nano/dev build 覆蓋，待使用者不操作時補跑 clean live e2e。

## 後續
1. InputEngine Phase 2（commit/AFM tail）；或 CINTable binary/text parser 拆分。
2. Quick-win：ClipboardActionCoordinators、ModeIndicatorUI、DataDownloader。
3. 每次拆分維持：scout → task split → reviewer → tests/build/full+minimal → 可行時 live e2e → MD report → PR merge。
