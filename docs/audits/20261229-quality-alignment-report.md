# Yabomish 品質對齊與驗證報告（2026-12-29）

## 範圍

- #56 AFM 續寫語言判定 POC（NLLanguageRecognizer 評估）
- #59 0.5.7-beta.2 打包／公證／安裝與 live IME `,,VA/,,VT/,,VS`
- #60 真實 suite／IM prefsChanged 與 `yabomishctl` 寫入、rollback、backup/restore
- #61 `skills/yabomish-settings` 與 API（`tools/yabomishctl.py`）端到端測試
- #62 #58 詞彙轉換全管線、邊界、效能與 OpenCC builder provenance
- #63 schema metadata 漂移檢查、動態鍵文件、CLI 測試接進標準測試入口
- #64 剩餘 `defaults write` 文件指引清理
- Issue hygiene：關閉 #50、#51（已交付）、#56（POC 結論 wontfix）、#59–#64；#52／#55／#58 先前已關閉

## 使用的 subagents 與工具方法

| 角色 | 工作 | 主要產出 |
|---|---|---|
| `AFM56POC` | #56 POC 研究與實作（未接 runtime） | `AFMLanguage.targetEnglishPOC`、105 assertions、`docs/audits/20261229-afm-language-poc.md` |
| `SelfReview` | 獨立 review 未 commit diff | 12 項 prioritized findings（見下方修正表） |
| `SkillE2E` | skill／CLI 指令範例與流程端到端測試 | `tools/test_skill_workflow.py`（6 tests）、skill 載入／備份注意事項 |
| `DocsAlign` | #64 文件稽核與清理 | site 第 7／10 章、`docs/usage.md`、`YabomishPrefs/Resources/help.md` |
| self search / research | 讀 `Prefs.swift`／`PrefsStore.swift`／`AFM*`／`ClipboardProcessor`／OpenCC 字典與 schema 來源 | 對齊鍵表、動態鍵、Legacy `suggestStrategy=char`、OpenCC commit pin |
| self review | 逐項驗證 review findings、修正後重跑測試與 live probes | 見「Review findings 修正」 |
| self e2e | 真實 suite 唯讀／寫入還原、通知送達、DMG 安裝、TextEdit + 真 IM 實測 | 見「驗證結果」 |
| ralph loop | 修正→測試→review→再修正，直到 Swift／CLI／skill／schema／site／DMG 全綠 | 最終一輪全部通過 |

## Review findings 修正（SelfReview → 已處理）

| # | 嚴重度 | 問題 | 修正 |
|---|---|---|---|
| 1 | P1 | OpenCC key 的傳統異體字（如 大衆/彙編/方便麪/僞/分佈/羣/製/複/臺）與 ICU 輸出不一致，61 筆詞條不可達 | `TaiwanTerms` 載入時對 forward key 做同一 ICU 正規化（含 `麪→面`、`殭→僵` 前置正規化）；新增 10+ alias 回歸測試（`大众汽车→福斯汽車`、`方便面→泡麵`、`僵尸进程→殭屍行程`…） |
| 2 | P1 | `的士` guard 只擋 `兵`，`他的士氣`／`他的士官`／`著名的士林夜市` 被誤切成 `計程車…` | 改為邊界 allowlist：只在句尾／標點／ASCII 或接「司機／站／費／票／行／街／佬／哥／姐／巴」時轉換；新增回歸測試 |
| 3 | P1 | `docs/settings-schema.json` 被 `.gitignore` 忽略，fresh checkout / CI 無檔 | `.gitignore` 加 `!docs/settings-schema.json`、`!docs/licenses/`；schema 現為可追蹤檔案 |
| 4 | P1 | `yabomishctl` 把 `aiAPIKey` 寫進 plist，但 app 實際讀 Keychain，造成靜默失效與明文殘留 | `aiAPIKey` 改為 schema `writable:false`（GUI／Keychain 管理）；`get` 只顯示 `[REDACTED]`＋presence（可偵測 Keychain），backup／profile 不含；CLI 拒絕寫入 |
| 5 | P2 | `repairMisconvertedTerms` 全域替換會弄壞合法的 `計程車兵分兩路`／`兵力` | 加後面字 guard（分／力／團／器／役／源／變／卒…）；測試 `計程車兵分兩路→出租车兵分两路`、`計程車兵力→出租车兵力` |
| 6 | P2 | CLI 未檢查 schema `variants`，對 nano 寫入不可用鍵 | `validate_changes` 加 suite 檢查；`set`／`apply`／`profile apply`／`restore` 傳入 target suite；測試 nano 拒絕 `afmSuggest` |
| 7 | P2 | backup／restore 只處理 schema 鍵，漏 `domain_*`／`appModeMemory`／`globalEnglishMode` 等 | schema 加 `dynamic_keys`；backup 收錄 schema managed + 動態鍵；restore 還原／刪除動態鍵（測試 `domain_it`、`domain_it_pri`、`globalEnglishMode`、`appModeMemory`） |
| 8 | P2 | restore 忽略備份記錄的 suite/domain，dev 備份可蓋 stable | restore 比對 backup `suite`/`domain`，不符即拒絕；新增 `--force-suite` override |
| 9 | P2 | `replace_all` 刪鍵錯誤字串沒匹配 macOS 實際訊息；rollback 只接 `Exception` | 加 `"could not find key"`／`"does not contain"` 判斷；rollback catch `BaseException`；文件改為「整 domain 更新 + rollback」不再宣稱嚴格 atomic |
| 10 | P3 | backup `--out` 對既有 0644 檔案不強制 0600 | 改 tempfile + `os.fchmod(0o600)` + `os.replace`；測試 pre-existing 0644 → 0600 |
| 11 | P3 | CLI 改 `suggestStrategy` 未清 `suggestLayerOrder`，策略不生效 | `apply_changes` 鏡像 app setter：策略改變且批次未指定 layer order 時自動刪除 `suggestLayerOrder`；測試覆蓋 |
| 12 | P3 | OpenCC Apache-2.0 只有連結沒有全文 | 新增 `docs/licenses/OpenCC-Apache-2.0.txt`（Apache 2.0 全文）並在 NOTICE 引用 |

額外由真實 suite 測試抓到：

- 真實 stable suite 有 legacy `suggestStrategy=char`，原先 schema allowed 只有 `general/domain` 導致 backup/restore 驗證失敗；已將 `char` 加入 allowed（原始碼 `SuggestionLayerOrder.swift` 有此值）並加 drift test。
- 廣播 JXA 若傳 `null, null` silently 不送達；已改 `$(), $()`，並加入真實 Swift observer 的 test（`test_broadcast_actually_delivers`）。
- `backup` 含風險鍵時，`restore` 需 `--allow-risky`；已寫入 SKILL 文件。
- `gen_prefs_table.py --help` 以前會重生檔案；已加參數檢查（`--help` 只印 doc，未知參數 exit 2）。

## 驗證結果（最後一次修改後）

| 檢查 | 結果 |
|---|---|
| `./yabomish.sh test` — Swift headless harness | **752 passed, 0 failed**（含 #56 POC／#58／#62 測試） |
| `tools/test_yabomishctl.py` | **22 tests, OK** |
| `tools/test_skill_workflow.py` | **6 tests, OK** |
| `python3 tools/gen_prefs_table.py --check` | OK（83 鍵；`docs/settings-reference.md` + `docs/settings-schema.json` 同步） |
| schema drift tests | key／allowed／min-max 對 Swift 原始碼全部命中 |
| `ruby tools/check-variant-matrix.rb` | 36 rows，無漂移 |
| `cd site && npm run build` | 13 pages 通過 |
| `bash -n tools/release.sh yabomish.sh`、`git diff --check` | 通過 |
| Builder reproducibility | pinned OpenCC commit `85cd9bb77114a9457f16e9cfddc2cb2cce7d96d9`，三個字典 SHA-256 驗證，重跑輸出 byte-identical |

### 真實 suite／IM e2e

- stable 唯讀 `yabomishctl.py get --suite stable --json`：83 keys 正常、`aiAPIKey` `[REDACTED]`；dry-run 前後 `defaults export` sha 一致。
- dev／nano read-only `get`：正常回 default，無誤寫。
- **prefsChanged live reload**：以 `yabomishctl.py set debugMode true --suite stable`（自動廣播）後，running `/Library/Input Methods/YabomishIM.app` 立刻重新載入並開始寫 debug.log（`applyInputModeIcon`／`setValue` 行出現；之前 debug.log 因 debugMode=false 不寫）；已還原 debugMode=false 與 debug.log 備份。
- **真實 suite backup/restore**：backup → 改成 debugMode=true → restore（`--allow-risky`，因隔離/真實 suite 有風險鍵）→ 還原成功、diff 僅 debugMode、無多餘 schema keys；動態鍵（domain_*／globalEnglishMode／appModeMemory）保留。
- 隔離 temp domain：`apply` 批次全好才寫、失敗 rollback、suggestStrategy 清 layerOrder、backup 0600 原子寫入、動態鍵還原、suite mismatch 拒絕、廣播實際送達，全部通過。
- **實機 TextEdit + 真 YabomishIM（0.5.7-beta.2）**：
  - `,,VA`：`美国的士兵 软件 鼠标 网络 内存` → `美國的士兵 軟體 滑鼠 網路 記憶體`；剪貼簿還原 yes
  - `,,VT`：`美国的士兵 软件 鼠标` → `美國的士兵 軟件 鼠標`；剪貼簿還原 yes
  - `,,VS`：`計程車兵與軟體、滑鼠、網路、記憶體` → `的士兵与软件、鼠标、网络、内存`；剪貼簿還原 yes
  - `,,VA`：`美国的士兵 与 著名的士林夜市` → `美國的士兵 與 著名的士林夜市`（`的士` guard 不誤轉）
  - debug.log 確認 paste fallback: `paste: PostEvent 未授權，fallback client.insertText`

### 打包／公證／安裝（#59）

- `Yabomish-0.5.7-beta.2.dmg`（4.8 MB）
- notarization submission：`56dbb3a4-4abf-4e99-aeb5-3b8d9f8f66b0` → **Accepted**，staple + validate 通過
- `spctl`：安裝器與安裝後 `/Library/Input Methods/YabomishIM.app` = **Notarized Developer ID**
- 安裝版 `CFBundleShortVersionString` = **0.5.7-beta.2**；app bundle `Contents/Resources/tw_terms.json` 存在且與 repo 檔 byte-identical
- `YABOMISH_ARCH=arm64 ./yabomish.sh build min` 也確認 min build 帶入 `tw_terms.json` 相同檔

### #56 AFM POC 結論

- 36 筆實測語境：POC 與現行「最後一個字母」heuristic **36/36 一致**（0 改善、0 惡化）
- 混排／短英文／晶晶體 NL 誤判明顯（`這個 API response 很慢` → id 0.394/en 0.357；`請參考（API）` NL zh 1.000 若無混排 fallback 會反轉）
- **Wontfix**：不接 runtime NaturalLanguage；保留 POC 純函式＋105 assertions 與 `docs/audits/20261229-afm-language-poc.md` 作為未來基準

## 已知限制／後續

- skill 不會被 omp 自動掃描 repo `skills/`；需 `omp --skill=skills/yabomish-settings`（已寫入 README／SKILL；discoverability 測試確認）
- Phase 2（Unix socket runtime status）依 #52 為選配，未做
- `yabomishctl` 的 `aiAPIKey` 唯讀；若未來要從 CLI 管理 Keychain 需另做安全輸入（不可放 argv／shell history）
- `replace_all` 為 `defaults import` + 逐鍵刪除的 best-effort 交易，崩潰於中間仍需 rollback；已 catch `BaseException` 並記錄限制
- CLI 只管理 schema 鍵 + 動態鍵（`domain_*`／`appModeMemory`／`globalEnglishMode`／`downloadedCorpusVariant`）；AppKit 自身鍵與未知 legacy 鍵不備份
- 本報告與所有修改目前在工作樹，**尚未 commit／push**；已安裝版本為本機 0.5.7-beta.2 DMG
