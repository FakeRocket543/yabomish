# Yabomish 使用說明

## 安裝

### 方式一：安裝包（推薦）

從 [GitHub Releases](https://github.com/FakeRocket543/yabomish/releases) 下載安裝包（檔名帶版號，例如 `Yabomish-0.5.16.dmg`），雙擊安裝器後依提示以管理員授權安裝；DMG 與內含 App 已經 Developer ID 簽署、Apple 公證並 staple：

| 安裝包 | 內容 | 首次下載語料 |
|--------|------|------------|
| `Yabomish-<版號>.dmg` | 輸入法＋設定程式（`/Applications/YabomishPrefs.app`）＋完整功能 | 首次精靈引導選擇：基本款約 15MB／全量約 100MB／暫不使用 |
| `Yabomish-<版號>-nano.dmg` | 輸入法＋nano 專用設定程式（`-DMINIMAL`：無聯想，描線版圖示） | 無下載 |

安裝完成後：

1. 系統設定 → 鍵盤 → 輸入方式 → `+` → 搜尋「Yabomish」→ 加入（nano 版搜尋「Yabomish nano」）
2. 按 `Ctrl+Space` 切換到 Yabomish
3. 首次使用會引導匯入 `liu.cin`（嘸蝦米字表，需自行取得）

### 方式二：原始碼安裝（開發者）

```bash
git clone https://github.com/FakeRocket543/yabomish.git
cd yabomish
bash yabomish.sh
```

選 `1) 編譯 + 安裝`，再於語料等級選 `1) 完整`／`2) 精簡`／`3) 極簡`（極簡為 `-DMINIMAL`、無聯想，設定程式同為 MINIMAL 編譯）。nano：`YABOMISH_NANO=1 ./yabomish.sh install`（需先 `./yabomish.sh build nano`）。

## 基本操作

| 操作 | 按鍵 | 說明 |
|------|------|------|
| 打字 | 字母鍵 | 輸入嘸蝦米碼 |
| 送字 | `Space` | 送出第一候選字 |
| 選字 | `1`–`9` | 選擇候選字 |
| 補碼選字 | `v` `r` `s` `f` | 快速選第 2/3/4/5 候選 |
| 刪碼 | `Backspace` | 刪除最後一碼 |
| 取消 | `Esc` | 清空輸入碼 |
| 送出原始碼 | `Enter` | 直接送出英文字母 |
| 萬用碼 | `*`（Shift+8） | 模糊查詢，如 `a*c` |
| 候選窗右鍵 | 右鍵／Control+點擊候選窗 | 調整對齊、透明度、字體大小，切換固定↔跟隨（游標／固定兩模式皆可；左鍵＝選字，右鍵＝調整顯示與模式） |

![候選窗右鍵選單（固定位置模式）](images/candidate-rightclick-fixed.png)

### 固定窗碰撞迴避

輸入位置貼近螢幕底部時（如終端機），固定窗會遮住正在輸入的那一行。設定 → 候選窗「碰撞迴避」三檔：

| 選項 | 行為 |
|------|------|
| 自動抬升（預設） | 碰撞時窗底抬到輸入行上方，間隙 0–40px 可調；離開碰撞區自動回家 |
| 隨游標 | 碰撞時暫時改為跟隨游標模式 |
| 不迴避 | 維持固定位置 |

- 打字中隨時可用 `,,RP` 讓固定窗歸位中央（重置拖拉偏移）
- **手動拖拉固定窗後會自動關閉迴避**（手動定位優先）——要恢復請回設定重新開啟
- 在無法回報游標位置的 app（少數跨平台 UI 框架）迴避不動作，維持固定

## 中英切換

| 操作 | 方式 |
|------|------|
| 切換中/英 | 快按切換鍵（預設 `Shift`，0.3 秒內放開）；切換時會交接未送出的組字緩衝（見下）；可在 設定 → 切換 改為 `Caps Lock`／兩者皆可／關閉 |
| 暫時英文 | 按住 `Shift` 不放，打完放開自動回中文 |
| 全型模式 | `Shift+Space` 切換半形／全型（全型模式下閒置數字→０–９、空白→全型空格、英文模式字母→ａ–ｚ／Ａ–Ｚ；`,,` + Space 仍直接輸出全型空格） |
| 目前模式 | 看螢幕中央 HUD：中文「Yabo」／英文「A」（英文 Caps Lock 大小寫另顯示 `abc`／`ABC`）；menu bar 圖示只代表系統輸入方式（整個 Yabomish），不會隨內部中英模式切換 |

- 切回 app 時的模式由 設定 → 切換「啟用時的輸入模式」決定：**記住各 app**（預設，依 app 分別保存你的切換，跨重開機有效）／**全域共用**（全機只有一個中英模式，最後切換者贏）／**一律重置中文**／**一律重置英文**——密碼欄、終端機場景不再每次手動切
 - 選 `Caps Lock` 時 ⇪ 變專用切換鍵，系統大寫鎖定會自動壓回（LED 不亮）；macOS 會丟棄過快的輕點，請「稍長按」
 - 選「關閉」時只能從輸入法選單切換，`Caps Lock` 恢復正常大寫功能
- **常駐模式指示器（可選，預設關）**：設定 → 模式提示 → 常駐模式指示器有兩個獨立開關，可單開或兩個都開：**選單列指示器**（在系統炸蝦圖示旁增加獨立的炸蝦標：彩色為中文、單色為英文，點擊切換）與**右下狀態窗**（非激活浮動藥丸，顯示可拖曳的炸蝦標：彩色為中文、單色為英文；可拖曳並記憶位置，閒置 4 秒變淡，滑過或打字恢復，點擊切換，右鍵可重設位置或關閉）。`Shift+Space` 切換全型時，兩者旁顯示「全」，回半形即消失；tooltip／Accessibility label 同步標示全型／半形。右下狀態窗另可調圖示大小（10–24 pt）、背景透明度（30–100%），全型時寬度自動增加。只反映 Yabomish 內部模式，**不改系統 menu bar 的 Input Source 圖示**；只在 Yabomish 是目前輸入方式時顯示，切到 ABC／其他輸入法自動隱藏，且不受「顯示模式提示」中央 HUD 開關影響
- **切換時交接組字緩衝**：

| 切換前狀態 | 方向 | 結果 |
|---|---|---|
| 中文一般 CIN 字根（ASCII 字母、非特殊模式） | 中 → 英 | 字根轉為英文字面送出，不必重打 |
| `,,` 指令、`PIN:`、萬用碼 `*`、注音／拼音／同音字 | 中 → 英 | 維持清除，不把指令字串送進文件 |
| 英文聯想 marked `engPrefix`（≤ 字表最大碼長） | 英 → 中 | 回填為小寫 CIN 組字並顯示 marked／候選窗，不自動送字 |
| 英文 prefix 超長或不合格 | 英 → 中 | 保留為英文字面，不默默消失 |
| 英文聯想關閉（字母已直接送出） | 英 → 中 | 無 marked 前綴可交接，維持直接切換 |
- 英文模式且 Caps Lock 真正控制大寫（中英切換鍵為 Shift 或全都不用）時，Caps Lock 狀態變化會顯示中央 `ABC`（開）／`abc`（關）；Shift 暫時大寫與 Caps Lock 當切換鍵時不顯示（見〈模式提示〉）

### 全型模式（空白、數字與英文）

按 `Shift+Space` 切換半形／全型模式（與傳統嘸蝦米操作相同），HUD 會提示「全型模式（空白／數字／字母）」或「半形模式」。

| 模式 | `Space` | 閒置數字鍵 `0`–`9` | 英文模式字母 |
|---|---|---|---|
| 半形（預設） | 一般半形空白 | 半形數字 `0`–`9` | `a`–`z`／`A`–`Z`（Shift 大寫） |
| 全型 | 全型空白 `U+3000` | 全型阿拉伯數字 `０`–`９` | `ａ`–`ｚ`／`Ａ`–`Ｚ`（Shift 大寫） |

- 中英文模式皆適用；全型模式在輸入法執行期間共用（切換 app 仍維持），重新啟動輸入法或開機後回到半形。
- 英文模式的全型字母直接送出，不經過英文聯想候選；中文組字中的數字選字、注音／拼音模式的聲調鍵、`Shift+8` 萬用碼不受影響；候選窗顯示時數字鍵仍優先選候選，先按 `Esc` 或送字關閉候選再打全型數字。
- 不必先切全型模式：輸入 `,,`（兩個逗號）再按 `Space` 可直接輸出全型空白 `U+3000`。

### 英文模式聯想

英文模式下打字會依英文字典即時顯示補全候選，數字鍵選取（設定 → 英數 可關閉；英數頁還可管理自訂詞）；選過的字會進個人詞庫，越用越準。密碼欄位等安全輸入期間不聯想。打完英文單字按空白後，英數頁「英文接續預測」另可預測下一個單字（數字鍵可鏈式連選，預設開）；「英文候選窗位置」可選跟隨游標（預設）／固定位置／同中文設定。

候選窗頁「英文候選」可讓英文候選獨立於中文樣式（字色／字體／固定窗透明度）；「中英樣式一致」鎖定（預設開）時英文全跟中文，解鎖後逐項覆寫，未覆寫的項目仍沿用中文設定。AFM 英文續寫（預設關）見下〈AFM 停頓補全〉。

### 密碼／安全欄位

macOS 安全輸入（密碼欄、Keychain 對話框）啟用時，輸入法預設暫停、按鍵原樣送達；若某 app 卡住安全輸入導致無法打字，可在 設定 → 切換 開啟「允許安全輸入時使用」。無論是否放行，安全期間一律不寫 debug.log、不學習字頻。

## 聯想輸入

送字後自動出現聯想建議，按數字鍵選擇。三層架構：

```
Layer 1: 詞級語料（萌典/維基/新聞斷詞）
Layer 2: 詞庫（成語、歇後語、俗諺、客語、韓語漢字詞⋯⋯）
Layer 3: 字級（bigram/trigram 預測下一字）
```

- 按 `Esc` 關閉聯想
- 虛詞（的、了、嗎⋯⋯）結尾自動停止
- 聯想層順序可在設定程式中拖拉調整（詞級語料／詞庫／字級聯想／Emoji 卡；Emoji 卡可關閉或移到最前）
- 聯想語料等級在「設定 → 聯想 → 聯想輸入」選：基本款（約 15MB）／全量（約 100MB，含 28 部專業詞典）／暫不用（不下載；已下載語料照用）
- **聯想候選窗停留秒數**：設定 → 聯想 → 聯想輸入，0–10 秒滑桿（`0`＝不清除；預設 6 秒）；只套用一般聯想與英文 next-word，與 AFM 分開

### AFM 停頓補全（自動成句）

- 設定 → 聯想 → 「AFM 停頓補全」（獨立於「聯想輸入」，預設關）開啟後，送字停頓一段時間（0.5–10 秒滑桿，預設 1.2 秒；亦可點 0.6／1.2／2.0 預設按鈕）且組字已空時，系統小模型（Apple Foundation Models，本機運行，不送出任何內容）依你最近打的這幾句話（最多 64 字，句號不清、換行才清）自動續寫或建議下一句開頭，候選以聯想列顯示，數字鍵選用：

- **續寫**（預設）：接續最後一段（12 字內）
- **下一句建議**：開啟「AFM 下一句建議」時改建議下一句開頭，與續寫互斥，同開時下一句優先
- **AFM 英文續寫**（預設關）：英數模式預設不觸發；開啟後停頓且組字已空時以英文續寫（40 字內詞界截斷、變體提示雙語），詞中（正打英文字）不搶英文聯想候選窗。語言跟隨輸入模式：**英文模式一律英文**（即使前文仍是中文）；中文模式依語境尾端判定（尾端 ASCII 字母→英文，否則繁中）
- **候選數**：1–3 條（預設 2）；每多一條會多呼叫一次模型（停頓為非同步，不卡打字）
- **AFM 建議顯示秒數**：0–10 秒滑桿，0＝不清除（預設 6 秒；亦可點 不清除／3／6／10 預設按鈕）；只影響 AFM，不影響一般聯想
- **退格重顯**：組字退至空時，30 秒內重顯最近一次成功建議（不重呼模型）；改寫前文後不會跳出舊建議
- **快速開關**：輸入 `,,FM` + Space 切換 AFM 停頓補全開／關（不需進設定；關閉後在途建議不顯示，開啟時若有語境會在停頓後重新排程）
- **會話語境**：`,,AFM〈文字〉` + Enter 臨時注入語境（上限 60 字，僅記憶體保存、不存檔；切換 app 即失效），`,,AFMR` 回預設；inline 組字只能收 ASCII，中文語境請經浮動窗貼上；單打 `,,AFM` 僅顯示用法 toast，不清除語境
- **門檻**：僅 macOS 26 以上、模型可用時生效；組字中、同音字／注音查碼模式不觸發；切換 app 時作廢在途建議並清快取，不會跳進別的 app。極簡／nano 版（`-DMINIMAL`）無此設定介面，自動鏈 inert（未開啟時零行為變化）

## 命令系統（`,,`）

輸入 `,,` 進入命令模式，再打命令碼 + `Space`：

| 命令 | 功能 |
|------|------|
| `,,T` | 繁體中文（預設） |
| `,,S` | 簡體中文 |
| `,,J` | 日文假名模式 |
| `,,SP` | 速打模式（僅最短碼） |
| `,,SL` | 慢打模式（僅最長碼） |
| `,,TS` | 繁→簡轉換 |
| `,,ST` | 簡→繁轉換 |
| `,,ZH` | 注音查碼 |
| `,,PYS` | 拼音查碼（簡體） |
| `,,PYT` | 拼音查碼（繁體） |
| `,,TO` | 同音字查詢模式 |
| `,,RS` | 重置字頻統計 |
| `,,RP` | 固定窗歸位中央（重置拖拉偏移） |
| `,,LH` | 查字歷史（反查選字記錄） |
| `,,RH` | 清除查字歷史 |
| `,,RL` | 重載字表＋擴充表＋自訂指令＋snippets |
| `,,PIN` | 固定同碼字排序 |
| `,,UNPINx` | 解除碼 x 的固定排序 |
| `,,SG` | 聯想開關 |
| `,,FM` | AFM 補句快速開關（切換 AFM 停頓補全，不需進設定） |
| `,,C` | 顯示當前模式 |
| `,,B` | 切回上一個 app |
| `,,F` | 切回下一個 app |
| `,,P` | 打開設定程式 |
| `,,AI` / `,,AI〈prompt〉` | AI 生成送到游標處--空指令開獨立浮動輸入窗(可打中文/空白,Enter 送出、Esc 取消);有內容直送。後端於設定→AI 選（本機指令預設 `fm`,30s 逾時／API 端點,60s／已存端點／本機 agent）;焦點切走改放剪貼簿 |
| `,,SUM` | 內建摘要：把剪貼簿文字送 AI 摘要成三行重點（預設繁中）；`sumtw`／`sumus`／`sumjp` 三語範本可於 設定→AI→一鍵指令 匯入並自訂，未匯入也可直接使用 |
| `,,AFM〈文字〉` / `,,AFMR` | AFM 會話語境設定／回預設（記憶體保存、不存檔、切 app 即失效，上限 60 字）；單打 `,,AFM` 僅顯示用法 toast，不清除語境；中文語境請經浮動窗貼上。詳見〈AFM 停頓補全〉 |
| `,,INSG` 等 preset 碼 / `,,PR` | 自訂預設 prompt--commands.json `type:"preset"` 條目(`name` 顯示名、`prompt` 樣板、`ai` 專屬來源);preset key 即指令:`,,INSG` 或 `,,INSG〈補打〉` 直接啟用(最長前綴、碼後字代入 `{input}`);`,,PR` 開浮動選單瀏覽(↑↓/數字鍵)、`,,PR〈碼〉` 前綴啟用;`{clip}`=剪貼簿全文;進 ,,AI 浮動窗可再編輯。保留碼（如 `zh`、`p`、`s`）與 `pr`、`ai`、`x`、`unpin`、`afm`、`tr` 開頭的 key 不能用作觸發碼，存檔時會擋下；設定→AI→一鍵指令可匯入 13 組內建範本（含摘要 `sum`／`sumtw`／`sumus`／`sumjp`）、每列綁 AI 來源。AI 分頁「已存端點」可從服務商目錄新增、每列「套用為連線」原子搬移 URL/model/key、「存為端點…」複製預設連線 |
| `,,H` | 命令說明 |

### 剪貼簿處理

| 命令 | 功能 |
|------|------|
| `,,V` | 貼上純文字（去除所有格式） |
| `,,VT` | 貼上並簡→繁轉換（純字形，不套用台灣用語詞彙） |
| `,,VS` | 貼上並繁→簡轉換（含台灣→大陸用語還原，例：`軟體`→`软件`、`計程車兵`→`的士兵`） |
| `,,VA` | 自動判斷剪貼簿語言：簡體→繁體（ICU 字形＋台灣用語詞彙，例：`软件`→`軟體`、`出租车`→`計程車`；`的士兵` 不誤轉為 `計程車兵`），繁體／英語／日語／混排／低信心原樣（toast 顯示「簡體 → 繁體」或「未轉換」）。若剪貼簿沒有文字但有圖片（例如截圖），改以 Apple Vision OCR 辨識（zh-Hant／zh-Hans／en-US），再套用同樣的簡繁／台灣用語轉換並貼上；文字與圖片同時存在時文字優先 |
| `,,TR` | 使用 macOS 26 以上的系統本機翻譯（Translation framework）翻譯剪貼簿文字；剪貼簿只有圖片時先以 Apple Vision OCR 辨識（zh-Hant／zh-Hans／en-US）再翻譯，文字與圖片同時存在時文字優先；預設目標語言在 設定 → 翻譯 → **系統翻譯** 選擇（預設繁體中文），可加語言後綴如 `,,TRen`／`TRus`（英文）、`TRtw`（繁體）、`TRcn`（簡體）、`TRja`／`TRjp`、`TRko`／`TRkr`、`TRfr`、`TRde`、`TRes`、`TRpt`／`TRbr`、`TRvi`、`TRth`、`TRid`，單次指定目標、不改設定；也可在 設定 → 翻譯 → **自定義翻譯指令** 新增 `,,TR<別名>`（別名限 1–16 字母、最多 64 筆，優先於內建；目標可選常用語言或輸入自訂 BCP-47 代碼）。不自動下載語言包、不上傳；文字上限 1500 字、逾時 30 秒。長文（超過 400 字）分段翻譯並持續顯示進度；來源文字 ≤200 字且 1 秒內完成、焦點／游標（選取範圍）／剪貼簿未變且不在組字中才自動貼上；超過 200 字、耗時超過 1 秒或任一狀態變更時改放剪貼簿並提示按 `Cmd+V` 貼上（或 `,,V`）；若中途剪貼簿已變更，保留新內容且不覆寫、不貼上（HUD 顯示未貼上） |

透過替換剪貼簿內容後模擬 Cmd+V 實現，換行正確保留，適用於所有 app；未授權 PostEvent（輔助使用）時會改用 IMK client 直接插入。`,,TR` 需要系統已安裝對應語言包；若尚未安裝，會提示「翻譯語言包未安裝」而不會自動下載。macOS 14／15 仍可正常啟動，執行 `,,TR` 時顯示「翻譯需 macOS 26 以上」；`,,VA` 與 `,,TR` 圖片 fallback 的 OCR 辨識期間持續顯示進度 HUD，完成／失敗訊息停留 3 秒；來源文字／辨識結果 ≤200 字且 1 秒內完成、焦點／游標（選取範圍）／剪貼簿未變且不在組字中才自動貼上，超過 200 字、耗時超過 1 秒或任一狀態變更時改放剪貼簿並提示按 `Cmd+V` 貼上（或 `,,V`）；若剪貼簿已變更則保留新內容、不覆寫也不貼上；原圖片剪貼簿在自動貼上後還原。

### 語境切換

| 命令 | 功能 |
|------|------|
| `,,XDF` | ⌨️ 預設（無專業詞庫） |
| `,,XTW` | 🇹🇼 台式（萌典、成語、台灣俗諺、地名、晶晶體） |
| `,,XCH` | 🇨🇳 中式（簡中模式、中國流行語） |
| `,,XTC` | 💻 科技（資訊、電機、數學、晶晶體） |
| `,,XS` | 儲存當前設定到 active 語境 |
| `,,XI` | 顯示當前語境名稱 |
| `,,XRS` | 重置語境（= ,,XDF） |
| `,,X` + 自訂碼 | 切換到使用者自建語境 |

語境切換會一次替換：輸入模式、聯想策略、詞庫組合、地區用詞。
在設定程式「聯想」分頁中可管理語境（右鍵編輯、複製、刪除、匯入匯出）。

### 自訂指令（commands.json）

在 `~/Library/Application Support/Yabomish/commands.json` 定義自訂 `,,` 指令：

```json
{
  "sf": { "type": "open", "app": "Safari" },
  "gh": { "type": "open", "app": "Ghostty" },
  "ss": { "type": "shell", "run": "screencapture -x ~/Desktop/shot-$(date +%s).png" },
  "ask": { "type": "hermes", "send": "幫我總結這篇", "url": "http://127.0.0.1:8765/ask" }
}
```

- `type: "open"` — 開啟/切換到指定 app
- `type: "shell"` — 執行 shell 命令（5 秒超時，非同步）
- `type: "hermes"` — 把 `send` 字串 POST 到本機 agent listener（預設 `http://127.0.0.1:8765/ask`，可用 `url` 覆寫），回覆插入游標處。接受純文字或 `{"text"|"reply"|"response"|"content": "..."}` JSON（60 秒逾時）。只送出 `send` 字串本身——不送鍵擊、不送輸入內容、無背景流量
- `,,RL` 重載字表時一併重載擴充表、自訂指令與 snippets
- 內建指令與模式碼優先於自訂條目。`pr`、`ai` 開頭的完整名稱若精確命中 text、shell、open、hermes 條目，該條目先執行；`x`、`unpin`、`afm`、`tr` 開頭的名稱永遠由內建處理（`afm` 為 AFM 會話語境、`tr` 為翻譯指令保留）。

## 查詢功能

### 同音字
- 打 `,,TO` + `Space` → 進入同音字模式（每次送字列出同音字）
- 用數字鍵選擇同音字
- 若開啟「**同音字自動退出**」：選字後自動退出同音字模式
- 若關閉：選字後仍留在同音字模式，再打 `,,TO` + `Space` 退出

### 注音反查
- 按 `,,ZH` → 輸入注音查嘸蝦米碼（`'`、`;` 皆直接送出，不進查碼模式）

### 拼音查碼
- `,,PYS` 或 `,,PYT` → 輸入拼音 + 聲調數字（1-4，空白鍵 = 一聲）

### 查字歷史
- 注音反查／同音字／拼音查碼**選字送出時自動記錄**（存在本機 freq.db，上限 1000 筆）
- `,,LH` + `Space` → 列出最近 20 筆（新→舊），格式：`字 碼 ←查詢`
- `,,RH` + `Space` → 清除全部記錄（`,,RS` 只重置字頻，不動查字歷史）
- 記錄會隨字頻一起透過 freq.json 同步（macOS syncFolder／iOS iCloud）

## 設定程式（YabomishPrefs.app）

開啟方式有三：打 `,,P`、輸入法選單「偏好設定⋯」、或直接執行 App（正式版 `/Applications/YabomishPrefs.app`）。nano 版的設定程式安裝在 `~/Applications/YabomishNanoPrefs.app`（使用者層、免 sudo，由輸入法選單「偏好設定⋯」或 `,,P` 開啟）。注意候選窗右鍵選單**沒有**「設定」項——右鍵是調整顯示與模式（見〈基本操作〉候選窗右鍵），狀態列圖示右鍵則是偏好設定入口。

側邊欄版面與 macOS 系統設定一致，頂部搜尋欄可直接搜尋設定項目。

### 設定程式的運作邏輯

- **單一來源**：設定程式直接讀寫與輸入法共用的 UserDefaults suite（stable `com.yabomishim.inputmethod.YabomishIM`；dev／nano 各自獨立），不另存設定副本。三種 variant 的 suite 不同，調錯版本會看起來「沒生效」。
- **即時套用**：設定程式每個 setter 寫入後呼叫 `postChange()`，透過 `DistributedNotificationCenter` 廣播 `com.yabomish.prefsChanged`；IM 收到立刻重讀偏好快照（`refreshSnapshot()`），AppDelegate 再以 0.5 秒去抖重載詞庫與自訂指令。匯入字表／快捷碼則廣播 `com.yabomish.reloadTables`。
- **反向同步**：IM 端 `,,SG`、`,,FM`、語境等修改也會廣播 `com.yabomish.prefsChanged`，開著的設定視窗收到後重讀並重繪。
- **手動改設定**：優先用 `python3 tools/yabomishctl.py`（`schema`／`get`／`set`／`apply`／`profile`／`backup`／`restore`；寫入前驗證、失敗 rollback、成功自動廣播 `com.yabomish.prefsChanged`）；完整 100 鍵見 `docs/settings-reference.md`（機器可讀 schema：`docs/settings-schema.json`；用法見 `skills/yabomish-settings`）。直接 `defaults write` 不會發通知，需重啟 IM 或自行補發 `com.yabomish.prefsChanged`，且須指定正確 variant 的 suite（stable `com.yabomishim.inputmethod.YabomishIM`；dev／nano 各自獨立）。
- **UI 依賴與執行期閘門不同**：父開關關閉時子項只灰階停用、數值保留，重新開啟即恢復；「顯示模式提示」不是灰階依賴，而是執行期 HUD 總開關（見〈模式提示〉）。候選窗「組字顯示」只影響中文組字顯示，不影響查表或英文大小寫。

### AI 助手與本機 skill

想在設定程式 GUI 之外，請 AI 助手幫忙開關功能時，repo 內附本機 skill `skills/yabomish-settings/SKILL.md` 與 `tools/yabomishctl.py`（不隨 App 安裝包打包；只有安裝版時可用 GUI 或 clone repo）：

- **omp**：`omp --skill=skills/yabomish-settings` 載入；omp 不會自動掃描 repo 的 `skills/`。
- **其他 agent**：把 `skills/yabomish-settings/` 複製或連結到該 agent 的 skills 目錄，或在對話中提供 `SKILL.md`。
- **直接下指令**：例如「用 yabomish-settings skill，幫我開啟打字機音效、音量設 60%」。agent 會先讀 `docs/settings-schema.json`，以 `tools/yabomishctl.py` 驗證／寫入並廣播 `com.yabomish.prefsChanged`，GUI 立即同步。
- **手動 CLI**：
  ```bash
  python3 tools/yabomishctl.py get typewriterSoundEnabled --suite stable
  python3 tools/yabomishctl.py set typewriterSoundEnabled true --suite stable
  python3 tools/yabomishctl.py set typewriterSoundVolume 0.6 --suite stable
  python3 tools/yabomishctl.py schema --json
  ```
- CLI 支援 `schema`／`get`／`validate`／`set`／`apply`／`profile`／`backup`／`restore`；`--suite` 可選 `stable`／`dev`／`nano`。寫入前驗證、失敗 rollback、成功自動通知 IM；直接 `defaults write` 不會通知，需重啟或補發通知。設定程式「說明」頁也有相同引導與「AI 助手與本機 skill」搜尋項目。

### Vault skill（BYOA，準備中）

repo 另附 `skills/yabomish-vault/SKILL.md` 與 `docker/tools/`，供使用者的 agent 透過 Yabomish 本地 MCP 操作 Obsidian vault；**本地 MCP（#107）與 Docker 實測尚未完成**，目前為可版本控管的文字合約與工具箱資產。

- **觸發詞**：`,,vault`、`,,report`、`,,notion`；也包含把選取文字寫進 vault、做深入報告、畫圖表。agent 會先呼叫 `get_selection` 與 `get_context`，再 `search_vault`，只寫 `00-inbox/` 的 `status: draft`，內部連結用 `[[Note]]`，不碰 `.obsidian/`。
- **安裝三步驟**：① 安裝 skill：`npx skills add yabomish/vault`，或在 agent 對話輸入 `/install yabomish-vault`（從 repo 用 `skills/yabomish-vault/`）② 確認 agent 已載入且本地 MCP 可連線 ③ 更新：`git pull` 或重新執行安裝命令；skill 為純文字，不需重裝 App。
- **Docker 圖表**：不得在 host 跑 Python；用 `docker run --rm --read-only --tmpfs /tmp:rw,nosuid,nodev,size=256m --cap-drop ALL --security-opt no-new-privileges --network none --memory 512m --cpus 1 --pids-limit 128 --user "$(id -u):$(id -g)" -v <vault>:/vault:rw yabomish/tools python chart.py --input /vault/00-inbox/data.csv --output /vault/attachments/chart.png`，Markdown 以 `![[chart.png]]` 引用。映像硬化參數、安全邊界與未驗證項目見 `docker/tools/README.md`；Docker 未啟動時不自動啟動 Colima，回 `docker_unavailable`。
- **本地 MCP 伺服器（#107）**：設定程式 → 輸入 →「本機 MCP 工具伺服器」可啟用開關（`mcpEnabled`，預設關）、設定連接埠（`mcpPort`，預設 8080，1024–65535）、以目錄選擇器設定 Vault 根目錄（`mcpVaultPath`）；畫面顯示 URL、可一鍵複製 URL／`mcpServers` 客戶端 JSON（不改 agent 設定），並明示只綁 localhost、tunnel 預設關閉。IM app 啟動時由 `McpSidecarController` 以 `/usr/bin/env python3 Contents/Resources/yabomish_mcp.py --port <port> --vault <vault> --audit-log <sharedDir>/mcp_audit.jsonl` 啟動 sidecar；停用／無效設定／螢幕鎖定／結束時終止，同一時間單一 vault、單一實例。提供白名單五工具：`get_selection`、`get_context`、`search_vault`、`append_inbox`、`create_chart`；`POST /mcp`（JSON-RPC 2.0）＋`GET /healthz`；Host／Origin 限 localhost、不隱式拉 Docker 映像、Docker 不可用回 `docker_unavailable`。也可 standalone 執行：`python3 tools/yabomish_mcp.py --port 8765 --vault /path/to/vault`（tunnel 驗證用 `YABOMISH_MCP_TOKEN` 或 `--token-file`；`--audit-log` 只記 tool／time／result，不記選取全文）。實機 AX 權限與真實第三方 agent client 流程待補。
- **驗證**：`python3 tools/test_vault_skill.py -v`、`python3 tools/test_docker_tools.py -q`、`python3 tools/test_yabomish_mcp.py`；端對端 MCP 流程（agent client）與 Colima build／digest 釘選待後續補測。

### 輸入

![輸入](images/prefs-input.webp)

- **匯入字表／使用中字表** — 預設嘸蝦米（`liu.cin`）；可切換並匯入倉頡三代／倉頡五代／倉頡速成（`cangjie3.cin`／`cangjie5.cin`／`cangjie-quick.cin`，皆由使用者自備，不內建、不打包）；各字表獨立不互相覆蓋，切換後即時通知 IM 重載；`,,` 命令與注音／拼音反查使用目前字表。`.txt` 擴充表仍為嘸蝦米擴充用
- **自動送字** — 碼打滿且唯一候選時自動送出
- **拆碼提示** — 送字後短暫顯示嘸蝦米碼
- **鄰鍵容錯** — 模糊匹配（打錯一碼也能找到候選字）
- **標點配對** — 打「自動補」
- **同音字多音** — 同音字查詢包含罕見讀音
- **同音字選後自動退出** — 選字後自動退出同音字模式（預設關閉）
- **Shift＋數字鍵** — 候選中直接輸出符號或數字（nano 版無此段）
- **固定同碼字排序／查字歷史** — 分頁底部可展開管理固定順序與反查記錄
- **蝦米詞快拼（實驗，2／3／4 字詞合併）** — 術語：以 3／4 碼用於詞輸入稱「詞快拼」；以嘸蝦米字表為基礎稱「蝦米詞快拼」，以倉頡字表為基礎稱「倉頡詞快拼」（尚未實作）。預設關閉。合併同一張表：**4 字 `HHHH`（4 碼，每字首碼）、3 字 `HHH`（3 碼，每字首碼）、2 字固定 `HTHT`（4 碼，每字首碼＋尾碼）**；H＝首碼、T＝尾碼。4字／3字排列可在設定頁自填 H/T；補碼例：4字 `HHHHT`（5碼：每字首碼＋末字尾碼）、3字 `HHHT`（4碼：每字首碼＋末字尾碼），2字維持 `HTHT`。啟動前先選語料（萌典／維基／新聞）與 Wiki 門檻 50 廣／100 精簡／200 嚴；「專業詞庫」頁可開詞快拼 adv（納入已啟用專業詞庫詞彙並優先）；「一般詞庫」頁可開「詞快拼一般詞庫」（納入已啟用一般詞典 2–4 字詞彙並優先）。輸入頁「生成詞碼表…」以本機 Swift 讀本機 `liu.cin`＋來源資料夾（本機自動下載路徑或 repo，自動偵測萌典 JSON／新聞、Wiki 詞頻 TSV）生成，不需自行匯入、不上傳、不內建、不打包衍生表；或手動匯入外部 .tsv。**混合模式**：一般嘸蝦米單字照常打；3 碼時一般 CIN 精確字優先再接 3 字詞；4 碼時一般 CIN 精確字優先再接 2／4 字詞候選（同詞去重；CIN 無精確字時詞候選優先於 fuzzy）；Space 選第1、`v/r/s/f` 選第2–5、候選窗其餘。合併表量測：559,152 詞／199,808 碼（2字 230,017、3字 248,363、4字 80,772；3字 HHH 撞碼嚴重 top-5 91.52%、最大同碼 227）；詳見 `docs/audits/20270101-word-quickinput-poc.md`；詞碼表不內建、不提交。

### 翻譯

![翻譯](images/prefs-translation.webp)

- **系統翻譯** — `,,TR` 剪貼簿翻譯的目標語言（繁體中文／簡體中文／English／日本語等 12 種；預設繁體中文）；也可在指令後接語言做單次覆寫（`,,TRen`／`,,TRus`／`,,TRtw`／`,,TRcn`／`,,TRja`…）；剪貼簿只有圖片時 `,,TR` 會先以 Apple Vision OCR 辨識再翻譯
- **使用說明** — 頁面列出翻譯步驟、單次指定語言、貼上結果（`Cmd+V` 或 `,,V`）、剪貼簿變更保護與圖片 OCR 操作（含 `,,TR` 圖片 fallback）
- **自定義翻譯指令** — 新增 `,,TR<別名>` 對應目標語言（別名限 1–16 個英文字母、最多 64 筆；JSON 物件存於 `translationCustomCommands`，由 IM 自動重讀）；目標可從常用語言選單選擇或手動輸入自訂 BCP-47 代碼（如 `ru`、`en-GB`），同名會覆蓋內建別名，實際仍依 macOS 系統翻譯支援與已安裝語言包
- **指令後綴速查** — 直接使用內建語言後綴（如 `,,TRtw`、`,,TRcn`、`,,TRen`、`,,TRja`）單次指定目標，不改上方目標語言設定

### 切換

![切換](images/prefs-switching.webp)

- **中英切換鍵** — Shift（預設）／Caps Lock／兩者皆可／關閉
- **啟用時的輸入模式** — 記住各 app（預設）／全域共用／一律重置中文／一律重置英文
- **密碼欄位放行** — 安全輸入期間強行使用輸入法（預設關）

### 英數

![英數](images/prefs-english.webp)

- **英文聯想輸入** — 英文模式下依字典即時補全，個人詞庫自動學習
- **英文接續預測** — 打完英文單字按空白後預測下一個單字（預設開；可鏈式連選）
- **英文候選窗位置** — 跟隨游標（預設）／固定位置／同中文設定
- **自訂詞** — 英文自訂詞清單管理（此處可刪除／全部清空；新增於英文模式打字時選「＋前綴」候選自動收錄）

### 聯想

![聯想](images/prefs-suggest.webp)

- **聯想輸入** — 送字後自動推薦下一字或詞；「聯想候選窗停留秒數」只套用一般聯想與英文 next-word（0＝不清除，預設 6 秒）
- **聯想語料** — 基本款（約 15MB）／全量（約 100MB，含 28 部專業詞典）／暫不用（不下載，已下載語料照用）；不隨聯想總開關灰階
- **方向鍵瀏覽聯想候選** — 預設開；關閉後方向鍵直接移游標（試算表／編輯器建議關）
- **聯想預先反白** — 反白第一個候選（預設關；數字鍵選字不受影響）
- **語境切換** — 點擊切換預設語境（預設/台式/中式/科技），右鍵可編輯或複製
- **用詞習慣** — 臺灣用詞 / 中式用詞（影響候選字排序）
- **聯想層順序** — 拖拉調整詞級語料／詞庫／字級聯想／Emoji 的優先順序（Emoji 卡可關閉或拖到最前）
- **AFM 停頓補全** — 獨立於「聯想輸入」，預設關；開啟後停頓（0.5–10 秒滑桿，預設按鈕 0.6／1.2／2.0）由系統小模型續寫／建議下一句（需 macOS 26 以上，僅本機）。子項：AFM 下一句建議、AFM 英文續寫（預設關）、AFM 候選數（1–3 條，預設 2）、AFM 停頓秒數、AFM 建議顯示秒數（0–10 秒滑桿＋不清除，預設 6 秒；只影響 AFM）。詳見〈AFM 停頓補全〉
- **詞級語料來源** — 切換萌典、維基、新聞

### 一般詞庫／專業詞庫

![一般詞庫](images/prefs-general-domains.webp)

- **一般詞庫** — 12 張卡片，可開關、拖拉排序
- **專業詞典** — 5 大類 28 個領域，兩欄 chip 佈局

![專業詞典展開](images/prefs-pro-domains.webp)

### 快捷碼

![快捷碼](images/prefs-shortcuts.webp)

- **空碼綁定**：用 4 碼空碼綁定自訂文字、agent 指令、prompt template。新增與匯入時會檢查碼長度、字表與一鍵指令的衝突
- **匯入匯出** — 支援 tab-separated .txt 格式
- **詞快拼個人優先詞庫（#83 MVP，本機）** — 以 `python3 tools/build_word_quick_personal.py --table ~/Library/Application\ Support/Yabomish/word_quick.tsv --docs <本機檔案或目錄...> --out ~/Library/Application\ Support/Yabomish/word_quick_personal.tsv --holdout-fraction 0.2` 從本機 `.md`／`.txt`／`.html`／`.docx` 統計既有詞，產生 0600 個人表；只重排既有詞快拼同碼候選（不產生新詞、不上傳、不改原字表）。`reloadWordQuick` 會自動載入；缺失／invalid 不影響原詞快拼。細節與限制見 `docs/audits/20270102-personal-word-quick-mvp.md`。
- **輸入校訂提示**（設定程式 → 輸入，`proofreadEnabled`，預設關）— 最近送出字詞若連續重複、常見虛詞雙字或相鄰重複詞，顯示「可能重複」；最新中文詞不在已下載詞庫時提示「詞庫查無此詞」（仍可送出、不自動改字）。本機 deterministic，無 AFM／網路。
- **詞庫查詢斷詞預覽** — 在詞庫查詢輸入文字時，以 macOS NaturalLanguage `NLTokenizer` 繁中斷詞顯示「斷詞：詞／詞」；純本機、不需下載模型（#85）

### 候選窗

![候選窗](images/prefs-candidate.webp)

- **選字窗位置** — 游標跟隨 / 固定位置（含 demo 預覽）
- **字型大小** — 游標模式／固定模式各一家（10–30pt）
- **字體** — 系統／圓體／明體／黑體／楷體（與模式提示共用）
- **字色、描邊** — 自訂文字色、字幕式描邊與描邊色、描邊粗細（0.5–4.0px）；反白列保留系統選取色
- **英文候選（中英分色）** — 「中英樣式一致」鎖定（預設開）時英文全跟中文；解鎖後字色／字體／固定窗透明度逐項覆寫，未覆寫沿用中文。英文聯想與英文 AFM 續寫共用此樣式
- **組字顯示** — 字碼大小寫：小寫 abc（預設）／大寫 ABC；內建即時預覽（`abc ／ [abc]` ↔ `ABC ／ [ABC]`）。只改變中文組字的顯示（游標模式的底線組字與固定窗的 `[abc]` 前綴），不影響實際輸入、選字、查表、字頻學習或英文大小寫；`,,` 指令、`PIN:`、注音與同音字括號維持原樣；英文組字／聯想 `engPrefix` 保留實際大小寫
- **固定窗背景** — 透明度（30–100%，只淡背景層、文字不透明）、對齊（左／中／右）、垂直偏移（0–64pt）；碰撞迴避三檔＋抬升間隙（見〈固定窗碰撞迴避〉——手動拖拉後迴避自動關閉）
- **顯示** — 橫向候選（游標模式橫排）、高對比（候選字加粗＋陰影）
- **拇指提示**（預設關）— 組字時候選窗底部角落顯示色點，位置＝這次該按的拇指：
  左手打完 → 右下點（右手拇指按）；右手打完 → 左下點（左手拇指按）。
  底部自動留條帶不蓋候選字；左右手顏色、透明度、大小皆可自訂，
  「顯示時機」可選僅隨游標（預設）或固定窗也顯示

### 模式提示

![模式提示](images/prefs-toast.webp)

此頁的「顯示模式提示」（鍵名 `showActivateToast`，預設開）是**模式 HUD 的統一總開關**，不是灰階依賴：

- **開關控制**：中英切換；`InputEngine` 特殊模式進出（速打／慢打／注音查碼／拼音查碼／同音字 `,,TO` 等）；英文模式 Caps Lock 的 `ABC`／`abc`；從其他輸入法切入 Yabomish 的提示
- **不受開關影響**：指令回饋／錯誤訊息（含 `,,C` 查詢當前模式）、拆碼提示、密碼欄位提示、首次使用提示、語料下載狀態與 LLM 結果提示——關閉後仍會顯示
- **英文 Caps Lock 大小寫提示**：只在 `englishToggleKey` 為 Shift 或全都不用（Caps Lock 真正鎖定大寫）、目前為英文模式、且 Caps Lock 狀態真的由開→關或關→開時顯示；Shift 暫時大寫、Caps Lock 被設為中英切換鍵時不顯示
- **字級、透明度** — 中央 HUD 提示的大小與不透明度（字體、字色、描邊在「候選窗」頁設定，與候選字共用）

### 介面

![介面](images/prefs-appearance.webp)

- **介面外觀** — 自動／淺色／深色
- **視覺效果** — 「完整」（macOS 26+ 啟用 Liquid Glass）／「無」（純色不透明）
- **打字機音效**（預設關）— 按鍵落下即播放（每按鍵一次，包含組字碼與選字鍵；不是送字才播）；同一鍵固定音色（字母與數字依實體鍵碼固定對應，標點有獨立短音；空白、退格、換行各有獨立聲音，不計數、不播行尾鈴）；可調 0–100% 音量與「試聽」。音效以背景預載低延遲引擎播放，但啟用期間引擎常駐（實測閒置約 2.5%、打字時約 2.8% 單核 CPU，關閉後停止）且輸出裝置有延遲（藍牙更明顯）；音效是附加回饋，追求最低輸入延遲或高速打字者建議關閉。Cmd／Control／Option 組合鍵、修飾鍵、功能鍵、Esc／Tab／方向鍵、自動重複與安全輸入欄位不播放
- **錯誤提示音**（預設關）— 只在需要提醒的失敗時播放（翻譯／OCR、`,,V` 系列剪貼簿無文字或無圖片、`,,AI`／一鍵指令／`commands.json` 自訂指令）；同錯誤 0.9 秒內不重複；可調音量與試聽。一般打字錯誤、未知命令與組字中按鍵不響；安全輸入與系統靜音不出聲，HUD 文字仍有
- **除錯記錄** — 記錄操作日誌到 `debug.log`，供除錯使用（安全輸入期間一律靜音）
- 音效素材為 CC0 錄音、AAC-LC（13 個 `.m4a`，約 39 KB），出處與雜湊見 `docs/licenses/sounds.md`

### 說明

![說明](images/prefs-help.webp)

- **設定關聯圖** — 圖解＋可折疊文字樹（父開關關閉時子項灰階並標原因）
- **情境 FAQ／快速模版對照** — 常見症狀解法與首次精靈三個模版對照
- **使用方法／快捷鍵速查** — 輸入、模式、命令速查；底部有「重新執行啟動精靈」按鈕

### 關於

![關於](images/prefs-about.webp)

- 版本與建置編號、回報問題、語料來源與授權（含炸蝦圖示 Twemoji CC-BY 4.0 署名、CC0 音效與 SoundType MIT）、同步資料夾、原始碼連結

### AI（設定程式 → AI）

![AI](images/prefs-ai.webp)

**一鍵指令**（commands.json 的 `type: "preset"` 條目）

- 觸發碼一般為 4 至 16 個小寫英文字母；1 至 3 碼與單字母不能用。內建摘要 `sum` 是唯一例外（3 碼、可與字表同碼，只在 `,,` 命名空間觸發，不影響字表打字）。
- 不能是保留碼（如 `rs`、`sp`、`zh`），也不能以 `pr`、`ai`、`x`、`unpin`、`afm`、`tr` 開頭。
- 除內建摘要 `sum` 外，不能是字表編碼，也不能是較長字表編碼的前綴。空碼才能用。
- 不能與快捷碼同碼，也不能與其他指令（text、shell、open、hermes）同碼。
- 每一列即時顯示狀態。有錯誤的列會標示原因，「儲存」停用，不寫入檔案。
- 找不到字表（liu.cin）時無法確認空碼，因此無法儲存。
- 「匯入預設範本」加入 13 組內建範本：`fany` 英翻中、`zhen` 中翻英、`jpzh` 日翻中、`defn` 找詞釋義、`wenb` 文言→白話、`gwen` 公文書體、`sum` 摘要（預設）、`sumtw` 摘要（繁體中文）、`sumus` 摘要（English）、`sumjp` 摘要（日本語）、`insg` IG 貼文、`thrd` Threads 短文、`code` 看程式碼。摘要家族未匯入時仍以相同內建 prompt 提供。

**快捷碼**（設定程式 → 快捷碼）

- 固定 4 碼。與字表同碼、或與一鍵指令、其他指令同碼的快捷碼無法新增。匯入時會略過這些碼並列出。
- 已存在的不合規快捷碼不會被刪除，列表會標示。

**同一個碼只能屬於一個區**（快捷碼、一鍵指令、其他指令擇一）。載入時已經重複的碼會標示，不會自動刪除。

**設定包匯入**會整檔取代 commands.json 與 ai-endpoints.json。寫入前會檢查版本是否為 1，並檢查每個鍵：觸發碼必須符合上面的規則，且不能與快捷碼同碼。只要有一個鍵不合規，整包都不寫入，最多列出 5 個問題鍵。含 shell 條目的設定包需要先確認。

**本機 AI 服務**：設定精靈自動偵測 Ollama（`http://127.0.0.1:11434/v1`）、LM Studio（`http://127.0.0.1:1234/v1`）與 oMLX（`http://127.0.0.1:8000/v1`）；也可在手動區自填 Base URL 與模型。oMLX 若啟用 API key 驗證，探測 `/v1/models` 會回 401；精靈仍會列出需要驗證的本機端點（標題顯示可能是 oMLX，請先確認服務身分）、在設定步驟提供 API key 欄位（從 oMLX 設定頁複製），且模型名稱必填（oMLX 省略 model 會回 422、空字串回 404；可用它的 `/v1/models` 查詢）。oMLX 在一鍵指令請建立「已存端點」（含 Base URL／模型／key）並選「端點：〈名稱〉」作為 AI 來源；`local:8000` 只保留給既有手動設定，不從精靈自動加入 preset 清單。`reasoning` 類模型可能超過 60 秒逾時或只回 `reasoning_content`，建議先用一般指令模型實測。

**API key** 由設定程式存在 macOS 鑰匙圈，不寫入 commands.json 或 ai-endpoints.json，檔案只記鑰匙圈的參照名稱。手寫在檔案裡的明文 `apiKey` 仍會讀取，但匯出設定包時會移除。為避免設定檔被改寫後把金鑰送到別的伺服器，`keyAccount: "endpoint/<名稱>"` 只會在其 Base URL 與目標 URL 相符時送出，`default` 也只會送往目前全域 Base URL；不符時不使用該 Keychain 金鑰。

**模型目錄**：開啟 AI 分頁時，若本次尚未載入，會向 models.dev 取得服務商與模型清單。請求只含公開目錄查詢，不含你的 prompt 或 key，但 models.dev 會看得到你的 IP 位址。

## 擴充表

放在 `~/Library/Application Support/Yabomish/tables/` 下，格式為 tab-separated：

```
編碼<Tab>內容
```

例如 `user_shortcuts.txt`（快捷碼綁定）：

```
agpt	請用繁體中文回答，並附上參考來源
asig	— FL, Developer
```

修改後打 `,,RL` + `Space` 即時重載。

## 語料架構

```
Layer 0: CIN 字表（嘸蝦米碼 → 字）
Layer 1: 字頻 + bigram + trigram（使用者學習 + 靜態統計）
Layer 2: 詞級語料（萌典/維基/新聞斷詞）
Layer 3: 詞庫（12 一般 + 28 專業）+ 兩岸標記 + 晶晶體
```

所有語料以 WBMM binary 格式儲存，mmap zero-copy 載入，查詢為 O(log n) binary search。

## 資料路徑

```
~/Library/Application Support/Yabomish/      # 正式版（dev 變體為 YabomishDev/）
├── liu.cin           # 嘸蝦米字表（使用者匯入）
├── liu.bin           # 編譯後二進位字表
├── word_quick.tsv    # 蝦米詞快拼詞碼表（實驗；使用者匯入，0600）
├── freq.db           # 字頻學習資料（SQLite WAL）
├── tables/           # 擴充表
│   └── user_shortcuts.txt  # 使用者快捷碼
├── commands.json     # 自訂 ,, 指令
├── ai-endpoints.json # 已存 AI 端點（API key 存鑰匙圈，不寫入檔案）
├── user_english_dict.json  # 英文自訂詞
├── user_snippets.json      # 使用者 snippets
├── contexts/         # 語境切換 profile
└── debug.log         # Debug 日誌（開啟時）
```

（`freq.json` 字頻快照只在 syncFolder 同步目錄讀寫——以設定程式「關於」頁或 `python3 tools/yabomishctl.py set syncFolder <路徑> --allow-risky` 設定，不在上述 Application Support 樹內。）

## 隱私與安全

- **安全輸入**：macOS Secure Event Input（密碼欄、Keychain 對話框）預設讓 Yabomish 暫停；安全期間不寫 `debug.log`、不學習字頻。`allowSecureInput` 是風險選項，僅在 app 卡住安全輸入時由使用者明確開啟。
- **除錯模式**：`debugMode=true` 會記錄操作與部分輸入文字（例如 commit、AFM 語境、自訂 prompt 前段）到 `debug.log`（安全輸入期間靜音）。只在除錯時短暫開啟，完成後關閉並刪除日誌。
- **本機檔案權限**：Application Support 目錄會在輸入法啟動時收緊為 `0700`；`freq.db`、`commands.json`、`ai-endpoints.json`、`user_snippets.json`、`liu.cin`、`debug.log` 等敏感檔收緊為 `0600`。`freq.db` 只存本機字頻與查字歷史，不參與雲端同步；只有明確設定 `syncFolder` 才會匯出 `freq.json`。
- **CIN 字表**：`.cin` 只被當作文字/資料解析，不會執行內容；編譯與 fallback 解析上限為 100 MB、500,000 行，超限或格式錯誤會拒絕載入。仍請只匯入可信來源的授權字表。
- **語料下載**：使用 HTTPS 與 manifest SHA-256 驗證；解壓只接受語料白名單檔案（`*.bin`、`terms_*.bin`、`emoji_char_map.json`、`region_*.txt`），不會覆寫 `commands.json`、`ai-endpoints.json`、snippets 或 Plugins。
- **自訂指令與 skill**：`commands.json` 的 `shell`／`open`／`hermes` 只在使用者設定並輸入對應 `,,` 指令時執行，不會由下載內容或 `yabomishctl.py` 自動執行；風險鍵（`aiCommand`、`aiBaseURL`、`syncFolder`、`currentContext`、`allowSecureInput`）需要明確 `--allow-risky`。`aiAPIKey` 只由設定程式寫入 Keychain，CLI 與備份不輸出。`yabomish-settings` skill 只能透過 `yabomishctl.py` 管理偏好，不應改寫設定檔或執行網路/shell 指令；不要把不可信的 skill 目錄連結進 agent skills 目錄。設定包匯入含 shell 指令時會先顯示確認；`,,RL` 重載後若載入 shell 指令會提示數量。已知限制與測試覆蓋見 [`docs/security.md`](security.md)。
- **輸入法信任邊界**：Yabomish 作為 active input method 本來就看得到你輸入的文字；請只從簽章/公證的發行包安裝，不要安裝來源不明的輸入法或讓不可信程式控制你的 agent 工具權限。

## YabomishDev 實驗變體

```bash
YABOMISH_DEV=1 ./yabomish.sh build && YABOMISH_DEV=1 ./yabomish.sh install
```

安裝到 `~/Library/Input Methods/YabomishDev.app`（免 sudo），bundle ID、資料目錄（`YabomishDev/`）、偏好 suite 皆與正式版隔離；Dock 圖示為黑剪影（正式版為彩色炸蝦）。`./yabomish.sh rollback` 可還原任一版本（install 自動保留 `.prev`）。

## 常見問題

**Q: 安裝後在輸入方式列表找不到 Yabomish？**
A: 登出再登入，或重新啟動。macOS 有時需要重新載入輸入法列表。

**Q: 打字沒有候選字？**
A: 確認已匯入 `liu.cin`。設定程式 → 輸入 → 匯入字表。

**Q: 聯想建議太多/太少？**
A: 設定程式 → 聯想 → 調整聯想開關與層序；詞庫頁可開關一般／專業詞庫。

**Q: 想用台灣用詞，不想看到中國用詞？**
A: 設定程式 → 聯想 → 用詞習慣 → 選「臺灣用詞」。中國用詞會自動降權（不是消失，只是排後面）。也可用語境切換 `,,XTW` 一鍵切到台式模式。

**Q: 聯想候選窗停留多久？可以跟 AFM 分開調嗎？**
A: 可以。設定 → 聯想 →「聯想輸入」區塊的「聯想候選窗停留秒數」只影響一般聯想與英文 next-word；「AFM 停頓補全」區塊的「AFM 建議顯示秒數」只影響 AFM。兩者皆 0–10 秒滑桿、0＝不清除、預設 6 秒。

**Q: 可以只開 AFM，不開一般聯想嗎？**
A: 可以。`afmSuggest` 已獨立於 `suggestEnabled`：設定 → 聯想可只開「AFM 停頓補全」、關閉「聯想輸入」，或反過來。兩者都開時，AFM ghost 顯示期間由 AFM 計時器主導，一般聯想不會另外排程收起。

**Q: 複製圖片要用 `,,VA` 還是 `,,TR`？**
A: 看目的：`,,VA` 是圖片 OCR 後套用簡繁／台灣用語轉換並貼上；`,,TR` 是圖片 OCR 後交給系統翻譯成目標語言（需 macOS 26+）。兩者都只讀圖片、文字與圖片同時存在時文字優先；長文、較慢或狀態變更時把結果放入剪貼簿，按 `Cmd+V` 貼上（或 `,,V`）。若剪貼簿真的沒有任何文字與圖片，`,,TR` 會顯示「剪貼簿為空」。

**Q: 翻譯或 OCR 貼上後，剪貼簿內容會變嗎？**
A: 自動貼上時，`,,TR` 與 `,,VA` 都沿用 `,,V` 的流程：暫存並寫入結果、模擬 `Cmd+V`，0.55 秒後還原原剪貼簿（期間若剪貼簿已被其他動作變更則不還原）。只有需要手動貼上時（長文、較慢、焦點／游標變更或組字中），翻譯／OCR 結果會留在剪貼簿等你按 `Cmd+V` 或 `,,V`。翻譯／OCR 途中若剪貼簿已變更，保留新內容、不覆寫也不貼上。

**Q: 打字機音效與錯誤提示音怎麼開？會拖慢打字嗎？**
A: 到 **設定 → 介面** 開啟「打字機按鍵音」或「錯誤提示音」，兩者預設關閉，各自有音量滑桿與「試聽」。打字機音效跟隨實體 keyDown（每個按鍵一次，包含組字碼、選字鍵與 `,,` 指令字元；不是送字才播）；先在按鍵處理完文字後再播放，不阻塞輸入；字母／數字固定音色、標點有獨立短音、空白／退格／換行各有聲音。Cmd／Control／Option 組合鍵、修飾鍵、功能鍵、Esc／Tab／方向鍵、自動重複與安全輸入欄位不播放。錯誤提示音只對需要提醒的失敗播放，不針對一般打錯，同一錯誤 0.9 秒內不重複。音效以背景預載的低延遲 `AVAudioEngine` 播放，但啟用期間引擎常駐（實測閒置約 2.5%、打字時約 2.8% 單核 CPU）且輸出裝置有延遲；音效是附加回饋，高速打字者或追求最低延遲者建議關閉；關閉時會停止引擎。安全輸入與系統靜音下不出聲，HUD 文字仍保留。

**Q: 為什麼錯誤提示音不是每個打錯都響？**
A: 依 #72 設計，只對翻譯／OCR 失敗、`,,V` 系列剪貼簿無文字或無圖片、`,,AI`／一鍵指令與 `commands.json` 自訂指令失敗等需要提醒的情況播放；一般錯字、未知命令與組字按鍵不響，避免吵雜。

**Q: 記憶體佔用多少？**
A: 約 70MB，大部分是 mmap 虛擬記憶體（OS 按需載入，不佔實體 RAM）。

**Q: 切到英文後，右上角 menu bar 圖示為什麼還是炸蝦？**
A: menu bar 圖示顯示的是 macOS 的「輸入方式（Input Source）」，不是 Yabomish 內部的「中英模式」。Shift／Caps Lock 只切換 Yabomish 內部模式，系統仍視為使用 Yabomish，所以圖示維持炸蝦；這不是設定漏開，也沒有「顯示英文圖示」選項（macOS 一個輸入方式只對應一個圖示）。目前模式請看螢幕中央 HUD（中文「Yabo」／英文「A」；英文 Caps Lock 大小寫另顯示 `abc`／`ABC`）。若你要 menu bar 圖示變成 A，請切換到系統的 ABC 英數輸入（Fn／Globe、Control+Space 或自訂輸入方式快捷鍵；也可在系統設定把 Caps Lock 設為切換拉丁／非拉丁輸入方式）。切到 ABC 會離開 Yabomish 內部英文模式，英文聯想、英文接續預測、AFM 英文續寫與 `,,` 指令等不會作用。蘋果內建輸入法看似會換圖示，是因為那個設定真的切到 ABC 這個 Input Source，而不是同一個輸入法內部的模式切換。

- **行列30、大易**：設定 → 輸入「使用中字表」可選行列30、大易，匯入自備 `array30.cin`；`,` `.` `;` `/` 為字根，`w+數字` 依字表延伸碼組字（其餘數字仍選字）；行列30、大易 命令前綴為 `[[`，嘸蝦米／倉頡維持 `,,`。

- **大易**（#77）：設定 → 輸入「使用中字表」可選大易，匯入自備 `dayi.cin`；0–9 與標點為字根，非數字 `%selkey`（`'[]-\6789`）可選字，命令前綴為 `~~`（單 `~` 後接非 leader 補送字面）；匯入時若字碼使用 `~` 會拒絕並提示；嘸蝦米／倉頡維持 `,,`。

- 多字表進階（#116）：`%quick`/`%quickkey` 行列一二級簡碼已解析為 quickCandidates API（依 gcin 規格不混入 Space 可選候選，UI 預覽待後續）；非數字 `%endkey` 可選字；`%space_style` 2 滿碼唯一自動送、4 不主動送；phase／display flags 目前 parsed-reserved；`.bin`-only 無 `.cin` 不保留 metadata。
- 多字表設定（#117）：快捷碼驗證長度依 active 字表最長碼（4–5 碼）；Welcome 第一頁可選字表 profile；`CommaCommandHelp` 顯示 active leader；PIN 支援任意字表碼長。
- 命令 leader（#118）：行列30／大易可在輸入頁「命令前綴」選 `[[`／`]]`／`~~`／`||`／`##` 或恢復預設；設定存 `command_leaders.json`（0600）；若字表字碼與所選 leader 首字衝突會拒絕並回報衝突碼；嘸蝦米／倉頡固定 `,,`。
- 真實字表測試（#115）：`YABOMISH_TEST_ARRAY30_CIN`／`YABOMISH_TEST_DAYI_CIN` 提供自備 `.cin` 執行 env-gated 測試；無字表時 skip，不打包字表。
