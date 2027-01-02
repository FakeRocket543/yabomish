# 2027-01-02 報告：Release Hardening 現況（0.6.1-beta；#80 更新）

## 目前版本與已完成
- 版本：`0.6.1-beta`（main 已合併 #85／#89／#95／#97／#101／#104／#105／#110／#111）。
- 自動測試：`./yabomish.sh test` **1295 passed, 0 failed**（含 Cangjie profile/engine 測試、補碼、校訂、schema 100 鍵、CLI/skill 測試）。
- 建置：`./yabomish.sh build full`（110M）與 `build nano`（2.7M）成功；MINIMAL 守衛矩陣 `check-variant-matrix.rb` 無漂移；`gen_prefs_table --check`／`bash -n`／`git diff --check` 通過。
- Prefs UI e2e：多字表 Picker（嘸蝦米已匯入）／詞快拼補碼 preset（HHHHT／HHHT）／詞庫查詢 NLTokenizer 斷詞預覽 已用重建 full app＋隔離 suite 驗證。
- Dev 安裝：`0.6.1-beta-dev.20270102.0240.b8d5a4f` 已安裝並套用補碼 prefs／補碼詞碼表（codes=289231）；dev 程序常駐。注意此 dev build 早於 godclass #104 與 Cangjie #110，最新 main 尚未重新安裝到 dev。
- 常駐指示器：24pt live 實測浮動窗 126×60（原 68×32），policy 測試涵蓋 10/13/18/24pt 與全形。
- 多字表平台：CINTableProfile（嘸蝦米／倉頡三代／五代／速成）＋ active 切換＋maxCodeLength 1–5 碼已合併（#110），取代舊 PR #81；四碼快捷碼／PIN／Welcome 精靈仍未依字表調整。
- 安全邊界：CIN 100MB/500k 行限制、語料 allowlist、0700/0600、Keychain URL 綁定、安全輸入抑制、fuzz/property/Lean 仍有效；新增 #95/#97 生成器來源限制、0600 輸出、一般／專業詞庫 WBMM 讀取、Cangjie 字表獨立路徑皆已測試。

## #80 checklist 狀態

| 項目 | 狀態 | 說明 |
|---|---|---|
| 凍結功能＋編譯／安裝／實測 | 部分完成 | full/nano build、dev 安裝（#95 補碼表）、Prefs UI e2e、指示器 live 驗證；尚未做完整 stable DMG 安裝／版本凍結 |
| 長時間 soak smoke | 未做 | 尚無長時間打字／多 app 切換／睡眠喚醒統計 |
| macOS 版本矩陣（14／15／26／27） | 未做 | 本機僅 macOS 27.3.1；macOS 14 target 編譯通過，但無其他版本實機 smoke |
| corpus binary parser fuzz | 未做 | CIN 文字／CINM fuzz 已有；corpus binary parser fuzz 仍缺 |
| stable／nano 安裝、公證、DMG、版本字串一致 | 未做 | 本輪未打包 DMG／公證／stable 安裝；dev install 已驗證流程 |
| 多字表平台抽象 | 大部分完成 | #110 已合併 CINTableProfile＋Cangjie；行列30／大易需 composeKeys／非數字 selectionKeys／commandLeader（#76/#77） |

## 尚未完成（release 前必要）
1. 以最新 main 重跑 dev/stable 安裝與完整 live smoke（含 Cangjie 切換、補碼、#, 指令、AFM/翻譯可用性）。
2. 長時間 soak：高速輸入、候選窗、模式切換、睡眠喚醒、多 app。
3. macOS 14／15／26／27 手動 smoke 矩陣。
4. corpus binary parser fuzz。
5. 版本凍結、DMG 打包、Developer ID 簽章／公證／staple／SHA-256、stable/nano 安裝驗證與版本一致。
6. #76 行列30／#77 大易 keyboard profile（若納入同版；否則明示不在 release 範圍）。

## 判斷
- 目前可作為 **0.6.1-beta 開發／個人 beta**：1295 自動測試＋full/nano build＋Prefs UI e2e 通過，功能面（詞快拼、校訂、多字表）健全。
- **尚不到對外 stable release**：soak、macOS 版本矩陣、corpus fuzz、DMG／公證／stable 安裝未完成；維持 beta 標示與上述 checklist。

---

## 2027-01-02 更新（main `6892a84` 後）
- **Live dev smoke 完成（單次 commit 驗收）**：dev `0.6.1-beta-dev.20270102.1527.6892a84` 實測嘸蝦米補碼詞快拼 `aaama `→金戈鐵馬；真實行列30表 `a `→一、`w1 `→，、`; `→口、`[a `→`[一`；真實大易表 `6 `→車、`ab'`→今、`ab[`→傌、`~a `→`~人`、`~~h` 指南（48 個 `~~`／0 個 `,,`）。詳見 `docs/audits/20270102-dev-live-smoke-6892a84.md`。
- **corpus binary parser fuzz（部分完成；deep reader fuzz 已補）**：
  - 新增 `testCorpusBinaryFuzz`（`Tests/test_properties.swift`，default tests **1507 passed**）：含 deterministic WBMM/PHMM/NRMM/TGMM fixture 正向與截斷拒絕斷言、`wbmmContains` 空字／大量 value cutoff、300 組隨機／截斷 header fuzz，以及公開查詢 API 負 limit 邊界。
  - 依 `CorpusFuzzScout` 靜態審查修正 `WikiCorpus.swift`：WBMM header 現驗證 `keyCount <= (valIndexOff-keyIndexOff)/12`（避免 malformed bin 被接受）；`loadTrigram/loadNER/loadPhrases/loadWordBigram/loadWordNews/loadJingjing` 改為完整驗證後才提交 metadata（修正失敗 reload 的部分覆寫；PHMM/NRMM header 邊界為 `8 + 10*kc`）；`loadJingjing` 停用／失敗時清零 keyCount/offsets；`readTgValues/readPhrases/queryWBMM` 夾住負 limit；`wbmmContains` 加空字 guard 與 value count 上限 128；`EnglishBigram.load` 同步加入 keyCount section 驗證與負 limit 夾住。
  - 後續再補深層 reader fuzz：`readTgValues`／`readPhrases` 已改 static 並加 `fuzzTGReadersForTesting`／`fuzzPhraseReadersForTesting` deterministic payload＋負 limit＋隨機截斷測試（default tests **1507 passed**）；完整 corpus fuzz（含實際 15MB 表 soak）與 RSS 上限仍列 release 前待辦。
- **e2e harness 限制**：`e2e_live` 的 NSTextField 無法可靠做同一欄位連續第二次 commit（一般嘸蝦米 `a ` 兩次亦只留一筆），多字 live soak 需改用 TextEdit / IMK client；本輪 soak 未完成。
- **macOS 14/15/26/27 矩陣、stable DMG／公證、版本凍結**：未完成，仍不建議對外 stable release。
- 最新 checklist：freeze/live smoke 部分完成（餘 Cangjie live、多字 soak）；corpus fuzz 部分完成；其餘 soak/matrix/DMG 未完成。
