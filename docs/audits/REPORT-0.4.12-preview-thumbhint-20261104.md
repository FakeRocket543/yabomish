# 候選窗預覽＋姆指提示 review 報告

日期：2026-11-04 · 範圍：兩個剛落地的功能
- Prefs「候選窗」頁預覽改用 `CandidatePreviewCell`（NSViewRepresentable → NSTextField）
- 姆指提示角落 pad 6→10；衍生發現注音/拼音手別未更新

方式：4 路並行（靜態保真比對、helper/死碼掃描、行為 attribute harness、thumb 影響面）＋swiftc 編譯＋`./yabomish.sh test`。

## 預覽保真：8 場景 0 偏差（修正後）

以「真實 `CandidatePreviewCell.makeNSView/updateNSView`」經 `NSHostingView` 實例化，vs `CandidatePanel.rebuildLabels`/`rebuildFixedLabel` 移植版逐屬性比對（.font/.foregroundColor/.strokeColor/.strokeWidth/.shadow）：

| 場景 | 結果 |
|---|---|
| system+未設字色 | ✅ 字體/labelColor/無描邊一致 |
| rounded+自訂色+描邊 | ✅ Yuanti TC/hex/-12.50% 一致 |
| selected+描邊 | ✅ accent 底+白字，描邊正確抑制 |
| kaiti fallback | ✅ Kaiti TC |
| hc+未設字色 | ✅ bold+label.shadow |
| fixed 系統字 | ✅ proportional systemFont（非 mono） |
| fixed hc | ✅ attrs .shadow（僅一般列） |
| fixed 反白 | ✅ 無 shadow（panel 行為） |

## 修掉的偏差（5 項）

1. **未設字色語義**：`candidateTextColor()` 以 key 存在與否判斷；預覽原本直接套預設 `#FFFFFF` → 淺色模式白字隱形。加 `PrefsStore.hasToastTextColor` + `textColorIsSet` 參數，未設回落 `.labelColor`。
2. **高對比陰影缺失**：cursor 走 `label.shadow` 全列；fixed 走 attrs `.shadow` 僅一般列。補 `hcShadow` 常量（黑 0.6α/blur 2/dy −1）與兩條路徑。
3. **fixed 模式系統字體**：panel `cachedFont`=proportional systemFont，預覽誤用 mono。加 `isFixed` 分支。
4. **反白圓角/全形數字**：panel label `cornerRadius 3`、`keyLabel` 數字轉全形（`１蝦`）；預覽補 `wantsLayer`+cornerRadius 3，字串改全形。
5. **strokeColor fallback**：panel `.black`，預覽原本 `.labelColor` → `nsColor(_:fallback:)` 加參數，描邊路徑傳 `.black`。

死碼清理：`CandidateFontStyle.color(_:fallback:)`（SwiftUI Color 版）無呼叫者，移除連帶 SwiftUI import。

## 姆指提示：衍生的真 bug（3 項已修）

| 問題 | 修法 | 檔案 |
|---|---|---|
| **注音/拼音組字時色點殘留上一個 CIN 手別** | 抽 `updateLastKeyHand(keyCode)`，三條實體鍵路徑共用（CIN 字母、zhuyin symbol、pinyin letter）；聲調鍵/選字鍵不經過，保留前一次手別 | `YabomishInputController.swift` |
| prefs 變更時已顯示的點不刷新（大小/透明度/開關要等下次組字） | `prefsChanged` observer 加 `updateThumbHintDot()` | `CandidatePanel.swift` |
| 設定頁 footnote 左右手歸屬寫反 | 改為「右手碼→左下橘黃=左手拇指；左手碼→右下青綠=右手拇指」 | `CandidateTab.swift` |

pad 6→10 量測：dot 內緣對角 ≈14.1pt，完全脫離 6/8pt cornerRadius 裁切區；代價是更往候選列文字內縮（cursor 直排左緣 6pt 內距、底 4pt，dot 會蓋到最後一列開頭幾 pt），屬可接受的視覺重疊。

## 殘留 nit（不修，記錄）

- 反白 highlight 是方形（panel 無圓角），與 `drawsBackground` 方形一致。
- 預覽省略 `[composing]` 前綴/`[modeTag]`（fixed 模式）——定位為樣式預覽，刻意不畫。
- `lastKeyHand` 在 backspace/escape 後不清空；下次組字會被第一個實體鍵覆蓋，且 `composingText.isEmpty` 時點不顯示，無害。
- `ThumbProbe` 報告的「dot 吃掉候選列點擊」：dot 是不透明 NSView，其範圍內點擊不會送到 label——範圍很小（8–16pt），可接受。

## 驗證

- `YABOMISH_DEV=1 ./yabomish.sh build min` + `build full`：✅ IM + Prefs 皆編過
- `./yabomish.sh test`：138 passed, 0 failed
- 行為 harness（`swiftc` 編譯真實 `CandidatePreviewCell`/`CandidateFontStyle`/`TextStyle`/`ColorHex`，經 `NSHostingView` 實例化後抓 `NSTextField` 屬性，vs `rebuildLabels`/`rebuildFixedLabel` 移植版逐屬性比對）：8 場景 0 偏差，/tmp/preview_harness 腳本+二進位可重跑
- Prefs app 實機：`-prefsSuite com.yabomishim.inputmethod.YabomishIMDev` 啟動 14:50 build（PID 37610）；AI 頁實畫截圖確認新標籤渲染（API 連線/Preset 欄標）
