# 中英模式切換緩衝交接（buffer handoff）

- 分支：`feat/mode-switch-buffer-handoff`（納入 `0.5.5-beta.4` 候選內容）
- 日期：2026-12-29
- 範圍：Yabomish 內部中英模式切換；不改 menu bar、不新增偏好設定

## 動機

原本 `toggleEnglishModeAndIcon()` 在切換中英時一律清除未送出的組字緩衝：

- 中文 CIN 組字中按 Shift → `engine.handleEscape()` 丟棄字根，要重打。
- 英文聯想的 marked `engPrefix`（`englishSuggest` 預設開）→ `resetEnglishSuggest()` 丟棄前綴，要重打。
- `setValue` 的 steady 選單切換路徑也清掉英文 prefix，與 Shift 不一致。

目標是讓「打錯模式後馬上切換」變成一次切換即可接續，而不是狀態顯示問題。

## 行為

| 切換前 | 切換方向 | 結果 |
|---|---|---|
| 中文一般 CIN 字根（純 ASCII 字母、非特殊模式） | 中 → 英 | 字根轉為英文字面送出；marked 清除；不重打 |
| 中文 `,,` 指令、`PIN:`、萬用碼 `*`、注音／拼音／同音字 | 中 → 英 | 維持舊行為：清除，不把指令字串送進文件 |
| 英文聯想 marked `engPrefix`（長度 ≤ 字表最大碼長、ASCII 字母） | 英 → 中 | 回填為小寫 CIN 組字並顯示 marked／候選窗；不自動送字 |
| 英文聯想 prefix 超長或不合格 | 英 → 中 | 保留為英文字面送出，不默默消失 |
| 英文聯想關閉時（字母已直接 insert） | 英 → 中 | 無 marked 緩衝可交接，維持直接切換 |

同一套交接規則同時用於：

- Shift 快按／Caps Lock 中英切換（`toggleEnglishModeAndIcon`）
- 輸入法選單 steady `setValue`（非回聲、非 activation 窗口）
- 非使用者意圖的 activation／回聲仍走原路徑，不交接

## 實作

- `YabomishIM/Sources/Shared/ModeSwitchHandoff.swift`
  - pure helper：`literalForEnglish(composing:isSpecialMode:)`、`chineseCode(fromEnglishPrefix:maxLength:)`
- `YabomishIM/Sources/Shared/InputEngine.swift`
  - `adoptComposingCode(_:)`：只接受一般中文模式、ASCII 字母、長度 ≤ `cinTable.maxCodeLength`；設定 composing 後通知 marked／候選，不自動送字
- `YabomishIM/Sources/YabomishInputController+EnglishSuggest.swift`
  - `transitionEnglishMode(to:client:)`：統一切換路徑；中→英交接字面、英→中回填／fallback；呼叫 `handleInputModeChangedForAFM()`
  - `toggleEnglishModeAndIcon()` 改呼叫共用 transition
- `YabomishIM/Sources/YabomishInputController.swift`
  - steady `setValue` 改走 `transitionEnglishMode`
- `tools/variant-matrix.yaml`
  - 新增 `mode-switch-handoff` 契約列（stable／nano 皆 in）

## 測試與驗證

- Headless `./yabomish.sh test`：**494 passed, 0 failed**（含新增 `testModeSwitchHandoff`：純規則＋engine `adoptComposingCode` 接受／拒絕案例）
- 隔離 controller e2e（`tools/e2e/main.swift` E18，因本機既有 E15 UI 段會 crash 而隔離編譯）：**23 passed, 0 failed**
  - E18a 中文 compose → 英文字面
  - E18b `,,` 指令不送入文件
  - E18c 英文 marked prefix → 中文 CIN compose／marked（注入 `engPrefix`＋marked 模擬；避免螢幕鎖定的 secure input 影響）
  - E18d 超長 prefix fallback 英文字面
  - E18e steady `setValue` 選單切換同樣交接
- `YABOMISH_DEV=1 ./yabomish.sh build min`：通過
- `YABOMISH_DEV=1 ./yabomish.sh build full`：通過
- `ruby tools/check-variant-matrix.rb`：35 rows、無漂移
- `python3 tools/gen_prefs_table.py --check`：78 鍵同步（本功能不新增偏好）
- `cd site && npm run build`：13 pages 建置通過
- `git diff --check`：通過

### 環境註記

- 整支 `tools/e2e/main.swift` 在 E15 既有 UI 環境段仍有 pre-existing crash（`E15a` 明體／字色斷言失敗後 abort），與本功能無關；E18 以隔離 harness 驗證全綠。
- `run_panel_e2e.sh` 本次 33 passed／2 failed，失敗在 `testFixedOverrideFalseUnderGlobalFixed`／`testNoOverrideFollowsGlobal`；原因是本機目前 main screen 為副螢幕（`visibleFrame.minY=1217`）使既有測試的 `origin y=700` 被判定底部溢出，修改未觸及 `CandidatePanel.swift` 或該測試檔，屬既有環境幾何假設。
- 尚未實作右側／右下常駐狀態指示器（#50 評估另案）；本文件僅記錄第 1 項緩衝交接。

## 後續注意

- 已 commit 的英文文字（非 marked）無法安全自動還原，維持手動刪除；文件已註明英文聯想關閉時沒有 marked 緩衝。
- `setValue` activation／echo 路徑不交接（系統狀態交付不是使用者明示切換）。
- 若要 productize，需再跑完整 e2e、安裝測試、更新 release notes 與 DMG；本輪尚未發佈。
