# 管理程式文字減量(ⓘ 收編)驗收報告(2026-12-23,ralph mode)

## 起因
使用者:管理程式文字太多,指引應做成問號或氣泡 hover。

## 設計定案
| 元素 | 處理 |
|---|---|
| ToggleRow/ChoiceRow desc(15+處) | 收標題旁 ⓘ popover;≤40 字另有 hover 氣泡。列單行化 |
| SettingsSection footnote(33 處) | 收標題列 ⓘ popover |
| disabledReason 灰階原因 | 保留 inline——動態狀態回饋非雜訊,灰階時唯一該直接可見的字 |
| wizard 首跑教學(6 處) | footnoteInline 逃生艙留 inline——程序性指示初見者必讀 |

## reviewer 審查(subq-savant)與修復
判定「需修」,七項+追加二項,裁決:
1. **灰階區段內 ⓘ 被 .disabled 級聯殺死**(必修)——盤點後真實受害面僅「詞級語料來源」
   3 顆語料 ChoiceRow(其餘三段內部無 ⓘ 可困)。修法:語料說明併入區段 footnote
   (標題列 ⓘ 在盒外永遠可點),雙路覆蓋零結構風險。未採 environment 大改:
   ContextBar/drag list 等自訂互動仍依賴級聯,拆遷風險大於收益
2. **ChoiceRow 巢狀 Button**(advisory 捕獲,必修)——重構 HStack+onTapGesture;
   複查發現失鍵盤可達性,補 .focusable()+space/return
3. wizard 引導收編(應修)——footnoteInline 逃生艙+6 處回填
4. 順手修:arrowEdge .bottom、help 閾值 40、accessibilityHint 取代 value、
   .secondary 對比、命中區 18×18、firstTextBaseline、popover 文字可選取
5. 驳回:help 空字串抑制(repo 既有同款無害)、雙機制冗餘(一瞥/完整各司其職)、
   layer.desc 收編(實值 6-7 字內容標籤,拖放列需可見識別)

## 自我檢討
- advisory #3 首次驳回是錯的:我當時只驗了標題列 ⓘ(盒外),漏看盒內列級 ⓘ
  同受級聯——reviewer 複查補獲。教訓:級聯類問題要分「容器外/容器內」兩層驗
- 審查者 17 分鐘偏慢,但其發現的必修項值回等待

## 驗證
- typecheck 雙變體 0 error 0 warning ✓
- 409/409 ✓ build+install 綠 ✓ dev prefs 已重開(最終態)
- 越界檢查:僅 3 預期檔(SettingsForm/SuggestionTab/AITab+Wizard)✓
- 實機目視(截圖於此機器不可得):留待使用者——重點:列單行化、
  點 ⓘ 彈 popover、灰階區段標題列 ⓘ 仍可點、語料區灰階時資訊可讀

## 已知取捨
- ⚠️ 隱私警告類 footnote 一併收編(AITab 進階區),依賴配置者主動點閱;
  若要恢復 inline 一行 footnoteInline: true 即可
- ⓘ 位置隨標題長度參差(reviewer P3):暫保留就近原則,觀察實感再議對齊欄
