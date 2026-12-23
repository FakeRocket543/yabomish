# 設定關聯性可視化 驗收報告(2026-12-23,ralph mode)

## 範圍
prefs app 關聯性三件套:①灰階連動 ②知識庫(help.md) ③(含)依賴表盤點。
排法重組(B 方案)本輪不動——依討論結論,關聯性做完若仍覺亂才談排法。

## 依賴表(碼證:InputEngine.swift:1116 聯想生成全在總閘後)
- suggestEnabled → 方向鍵瀏覽/預先反白/AFM 總開關+語境/聯想層/語料來源三段
- afmSuggest → 下一句/英文續寫/候選數/停頓秒數/顯示秒數
- panelPosition → cursor/fixed 專屬項;toastStroke → 顏色/粗細
- corpusVariant=none 非依賴(不下載但已裝照用)——不做 gate

## 施工(spawn 雙 agent 並行)
### DependentRows(UI 機制,3 檔)
- SettingsForm:ToggleRow/SegmentedRow/SettingsSection 加 disabledReason 參數
  (非 nil 時 disabled+opacity 0.5+原因前綴,accessibilityHint 同步)
- SuggestionTab:AFM 子項撤隱藏改灰階;**傳遞式三元**(先擋祖父「需開啟聯想輸入」,
  聯想開而 AFM 關才示「需開啟 AFM 停頓補全」)——子項原因永遠指向最近的未滿足父
- CandidateTab:toastStroke/panelPosition/fixedAvoidance 三族同法;
  順手捕獲次級依賴(抬升間隙需 raise)
- EnglishTab:查無可 gate 子項(自訂詞屬編輯體系),不動——正確判斷

### HelpKnowledge(知識庫,1 檔)
- help.md 2 行 → 81 行五章節:設定關聯圖(文字樹)/情境 FAQ 6 題/
  快速模版對照/相關連結;開頭反向解釋灰階連動規則本身
- markdown 無表格無 HTML(AttributedString 渲染限制內)

## self review 捕獲
- WelcomeView templateButton 的 `return` 觸 ViewBuilder warning(我自己前輪留下)——修除,
  現 0 error 0 warning
- agent 自述 typecheck 不採信,全量復驗雙變體

## 驗證
- typecheck 雙變體 0 error 0 warning ✓
- 409/409 測試 ✓(無新邏輯故無新測——純 UI 層)
- full build+install 綠 ✓ dev 版 0.5.5-dev 在役
- e2e:prefs 啟動活存無崩(SwiftUI 視圖層級有錯會啟動即崩)✓
- 截圖目視:本機環境 CGWindowList 取不到窗(既有環境限制),**最終目視待使用者**
- 越界檢查:git status 僅 4 預期檔 ✓

## 已知邊界/後續
- 排法重組(B 方案分群)未做——觀察此輪效果後再議
- (i) popover 詳解(方案④)未做——觀察
- AFM 子項灰階後聯想頁略長——可發現性與版面密度的取捨,目前偏可發現性
