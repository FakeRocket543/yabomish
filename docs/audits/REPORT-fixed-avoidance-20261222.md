# 固定窗碰撞迴避 + ,,RP 歸位——實作報告

日期:2026-12-22 · 分支:main(dev 通道先行) · 測試:401/401

## 需求脈絡

固定窗錨在螢幕底(Dock+fixedYOffset)。終端機類 app 的輸入行也貼底——
候選窗蓋住正在輸入的那一行,使用者在盲打。游標模式無此問題,
但固定窗使用者需要自動迴避。

## 交付

### A. 碰撞迴避三檔(固定窗專用)

prefs「候選窗 → 固定窗背景」新增「碰撞迴避」:

| 檔位 | 行為 |
|---|---|
| 不迴避 off | 現行行為,永不動 |
| 自動抬升 raise(預設) | 碰撞時窗底抬到輸入行頂+間隙(px,stepper 0-40,預設 8) |
| 隨游標 followCursor | 碰撞時該輪改走游標定位(保留固定窗外觀/字級) |

純幾何決策抽在 `Shared/FixedAvoidance.swift`(無 AppKit 依賴,7 案例單測覆蓋)。

### B. 觸發語意(設計核心)

- **2D 交集**:水平垂直都要相交才觸發。垂直帶相交僅表示游標在底部,
  窗是內容寬緊湊橫條——置中窗 vs 左緣游標垂直相交但沒蓋字,
  水平納入才是「真的碰撞」的嚴格判定(使用者明確要求嚴格)。
- **水平 8px 提前量**:插入點是文字右緣,再打一碼就鑽進窗底,
  提前一字寬觸發免「先遮一下才抬」的閃爍。
- **判定對象恆為家位**:不隨迴避移動,無振盪,不需遲滯。
- **無效游標 rect → 完全不動作**:無 IMK 定位的 app 零回歸。
- 螢幕比例帶(底部 1/3 等)經討論後**不採用**:交集判定本身
  已隱含底部區域,比例帶是冗餘的粗糙近似。
- 顧問「純垂直帶」反向意見**驳回**:終端機插入點在文字右緣,
  近期打字滑進窗底時插入點必然接近窗水平區,2D 時機天然正確;
  反向移動插入點的長行編輯是邊界案例,可接受。

### C. ,,RP 歸位指令

重置 fixedAlignment=center + fixedYOffset=8.0 並立即重排,
toast「候選窗已歸位（中央）」。適用:拖拉後悔、位置漂移。
"rp" 已入 CommaCommandRunner.reservedCodes + AIConfigValidation 副本
+ 測試比對清單(三處同步,testAIConfigReservedCopyMatchesRunner 保護)。
無 "pr" 前綴衝突(精確比對)。nano(MINIMAL)同編——nano 有固定窗模式,正確。

### D2. 拖拉即關迴避(使用者設計裁決 2026-12-22 追加)

手動定位優先於自動化:拖拉寫回 fixedYOffset 時,若迴避非 off 則一併翻成
off——拖拉的語意是「我要它在這」,迴避再搬就是軟體與人打架。狀態全在
可見偏好鍵(無隱藏旗標);恢復路徑=設定頁手動重開。,,RP 只管位置歸位,
不洗明示的 off(區分「拖拉關的」與「自己關的」需要隱藏狀態,拒絕)。
prefs 說明文已在場告知此行為。

### D. 拖拉寫回硬化(顧問審查抓到的互動 bug)

原 mouseUp 無條件把 frame.y 寫回 fixedYOffset——抬升生效時
誤點空白處會把抬升位置烘進家位,逐次上漂。修:dragStartY 比對,
位移 >0.5px 才寫回,純點擊不寫。

## 鍵位契約

| key | 型別 | 預設 | 端 |
|---|---|---|---|
| fixedAvoidance | string | "raise" | IM snapshot + prefs mirror |
| fixedAvoidanceGap | double | 8.0 | 同上 |

matrix yaml prefs_keys 已同步(check-variant-matrix 無漂移)。

## 驗證

- 雙編譯門 full/min 綠、prefs 編譯綠(正規檔案清單)
- 401/401(含新增 10 項幾何檢查:無碰撞回家位/off 不動/raise 抬升量/
  水平 miss 不觸發/8px 預判觸發/followCursor nil 語意/頂端 clamp)
- dev binary 鍵與 toast bytes 級在冊;dev prefs 16:47 新裝(~/Applications/)
- dev suite 無鍵=預設 raise 生效(未設值正確)

## 已知邊界

- 多行輸入框:抬升後可能蓋到輸入框前幾行,但現行輸入行保證可見——
  底部輸入區無兩全,這是最優解
- 迴避生效中拖拉:寫回的家位以抬升位置為基準,語意怪但罕見,,,RP 可救
- 無 IMK 定位實作的 app:迴避不動作(設計內)

## 自審結論(代理審查卡住改人工交叉審)

審查子代理 75 分鐘無產出終止,改人工交叉審。顧問四則意見裁決:

| 意見 | 裁決 |
|---|---|
| 拖拉寫回烘入抬升位置 | **成立,P1 已修**(dragStartY 比對) |
| rp 未入 reservedCodes | **成立,P1 已修**(三處同步+測試保護) |
| 應改純垂直帶觸發 | **驳回**——2D 時機天然正確(插入點=文字右緣) |
| rp 應走 delegate | 已實作(本意見重複確認) |

人工補抓一处:avoidanceCaretRect 跨 session 殘留——deactivateServer
現清 nil(他 app 座標誤判防線)。其餘面核查無誤:座標系(y-up)正確、
fallbackFixed 無效 rect 自然無迴避、多螢幕走 targetScreen+visibleFrame、
MINIMAL rp 編入正確(nano 有固定窗)。

**Verdict: SHIP**
