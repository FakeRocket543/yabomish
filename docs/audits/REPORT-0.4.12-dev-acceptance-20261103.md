# REPORT dev(beta)版編譯驗收 — 2026-11-03

HEAD `19cc2d3`｜macOS 27.0.1 arm64｜目標：dev 變體編譯＋安裝＋LLM 鏈路實機驗收。

## 完成標準

`YABOMISH_DEV=1 ./yabomish.sh build full` 0 錯 → dev 安裝進 `~/Library/Input Methods` → `select_im` 0 → 單元測試全綠 → `,,AI` inline＋preset＋`,,PR`＋真實 fm 四路 e2e 全綠 → 本報告落盤。

## 一、編譯（✅）

| 步驟 | 結果 |
|---|---|
| `YABOMISH_DEV=1 ./yabomish.sh build full` | exit 0，~30s，`YabomishDev.app` **109M**，版號 `0.4.12-dev.20261103.0102.19cc2d3` |
| `YABOMISH_DEV=1 ./yabomish.sh build min` | exit 0，~25s，**2.3M**（`-DMINIMAL`，無 ngram/詞庫） |
| `./yabomish.sh test` | **138 passed, 0 failed**（44 函式，~14s） |

注意：`build_im` 開頭 `rm -rf` staging，min 會蓋掉 full 的 staging——發布前重編 full 即是正式產物。

## 二、安裝（✅）

- `YABOMISH_DEV=1 ./yabomish.sh install` exit 0：`~/Library/Input Methods/YabomishDev.app`，bundle `com.yabomishim.inputmethod.YabomishIMDev`，`0.4.12-dev`；Prefs `~/Applications/YabomishDevPrefs.app`（`…IMDev.prefs` suite）。
- `.prev` 保留在 `~/Library/Application Support/YabomishDev/*.app.prev`，`Input Methods/` 內無殘留——0.4.11 幻影註冊修正在。
- `select_im com.yabomishim.inputmethod.YabomishIMDev` → 0；`fm respond` 基線 ~0.85s。

## 三、靜態 review（13/13 成立，5 bug）

CHANGELOG 0.4.11 十三條逐條有行號證據（詳 `local://ralph-review-llm.md`）。真實 bug：

| ID | 等級 | 內容 |
|---|---|---|
| A | 中 | AITab provider 回選（程式化改 `providerID`）觸發 onChange，靜默蓋掉使用者已存 `aiModel` |
| B | 中 | `pr` 前綴分支在 `expandText/tryExecute` 之前，吞掉 `pr*` 開頭自訂指令——違反 0.4.9 不變量，`ai` 有文件、`pr` 無 |
| C | 低 | preset 空字串 `name` 存檔，`?? k` 擋不住，picker 顯示空白 |
| D | 低 | controller 解構時 in-flight 結果整份丟棄（`guard let self` return） |
| E | 低 | PresetPicker 超範圍數字鍵靜默無反應 |

## 四、LLM e2e（12 passed, 0 failed，1 SKIP 有理由）

harness：合成 `handleLetter/handleSpace` 打真 `InputEngine`＋delegate spy；controller 真實 `handleWithNewEngine`＋真 `fm`；臨時 `commands.json` 注入 preset。

| 項 | 結果 |
|---|---|
| L0 空 `,,ai` 開窗不直送 | PASS |
| L1 `,,aix` inline 直送 `"x"` | PASS（protocol 見證有效，不再 no-op） |
| L2 未知 preset 回 nil | PASS |
| L6a `resolvePreset` 最長前綴＋rest | PASS（`e2e某某`→`e2e/某某`） |
| L6b `{input}` 代入＋`{clip}` 保留 | PASS（`把以下翻成英文：某某（context:{clip}）`） |
| L6c 測試 preset 還原 | PASS |
| L4a/b dev suite 偏好讀寫 | PASS |
| L4c `fm` 真實回覆 | PASS（`早安`） |
| L7 controller 真實 `,,aix`→fm→`insertText` | PASS（收到回覆插入游標） |
| L5 空 `,,pr` 開 picker | PASS（items=0，因 e2e 跑 stable 空 commands） |
| L3 真實 preset（dev 4 個） | 另行驗：`code/fy/ig/th` 前綴＋rest 全中，`{clip}` 佔位符在 |

L3 SKIP 理由：e2e binary 跑在 stable suite（空 commands），dev 真實 `commands.json` 另行驗過全中。

## 五、限制

- 未驗 live GUI 鍵盤鏈（CGEvent 注入到 e2e app 無送達——環境限制，改 controller 層合成事件覆蓋同等分流）。
- 未驗 HTTP mode 實彈（無第三方 key；`runAIHTTP` 只做靜態審查＋guard 確認）。
- 未驗 TIS 官方啟用綁定（需手動系統設定；`select_im` 回 0 僅 enable＋select 呼叫成功）。

## 六、改進清單

P0（規格書 R1–R4，已立項不動工）：
1. inline `,,AI…{clip}` 不展開——L1 證實原文直送，HTTP 下成 dead text；`requestLLM` 以 `clip` 快照統一展開。
2. Bug A：provider 回選覆寫 `aiModel`——回選加 flag 跳過一次 onChange。
3. Bug B：`pr*` 自訂指令被吞——pr 分支先查完整命中非 preset，或文件明示保留字。
4. AITab preset footnote 補 `pr`；存檔 trim＋lowercase＋碰撞警告。

P1：
5. Base URL strip `/chat/completions` 後綴（防 double path）。
6. Provider 233 項加 filter；`api==nil` 項目 disabled。
7. e2e 包 `.app` 隔離 suite（本次手動清 stable 污染，見下）。

P2：
8. 空 `name` fallback、`aiModel` 留空語意、`ps` argv 警告進 footnote、註解漂移兩處。
9. `,,AI` 生成中 toast 文案按 `aiCommand` basename（ollama 顯示 "fm 生成中…" 誤導）。

## 七、副作用清理

- e2e L4/L7 寫入 stable suite 的 `aiMode/aiCommand` 已 `defaults delete` 清除，dev suite 未動。

## 八、改進 round 1 已落地（本報告之後）

- Bug A 修復：`AITab.swift` 回選以 `suppressProviderWrite` flag 抑住一次 `onChange`，不再蓋 `aiModel`。
- Bug C 修復：`CommaCommandRunner.presets` 空字串 `name` 回落 `key`。
- Footnote 修正：`pr/ai` 開頭保留字＋精確碼區分（`ch07 §7.4` 已對，GUI 補齊）。
- 驗證：Prefs min 重編 OK、單元測試 138/138、LLM e2e 12/12 回歸全綠；stable suite 污染已清（大小寫雙域 dump 確認無 `ai*` 殘留）。
- `~/Library/Application Support/YabomishDev/commands.json` 真實 4 preset 未動；臨時檔已刪。
- `/tmp` 產物（`e2e_llm*`、`l3e2e_bin`、`postkeys`、`select_im`）保留可重跑，不在 repo 內。
