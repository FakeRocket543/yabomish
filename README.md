# Yabomish 🦐

macOS 輸入法，純 Swift、零依賴，支援嘸蝦米字表（liu.cin 需自備）。可靠、高速、打起來流暢；中英切換簡便，高速輸入不吃字。打字、查碼、繁簡轉換、系統翻譯與圖片 OCR 在本機運作。網路只在以下情況使用：首次打字時下載聯想語料；使用 AI 功能時，prompt 與 `{clip}` 會送到你設定的端點（Apple Intelligence 與 127.0.0.1 的本機服務不離開這台 Mac）；開啟設定程式的 AI 分頁時，若本次尚未載入，會向 models.dev 取得服務商目錄。

📖 **[官方網站](https://yabomish.lcn.tw/) · [使用手冊](https://fakerocket543.github.io/yabomish/) · [討論區](https://github.com/FakeRocket543/yabomish/discussions)**

## 需求與相容性

- macOS 14.0（Sonoma）以上（Apple Silicon 與 Intel；安裝包為 universal 二進位）
- 嘸蝦米 CIN 字表（`liu.cin`，使用者自行取得）
- 原始碼安裝另需 Xcode Command Line Tools（DMG 安裝不需要）

| 系統 | 輸入法本體 | AFM 停頓補全 |
|---|---|---|
| macOS 26 以上（Tahoe／27） | ✅ | ✅（Apple Foundation Models 本機模型） |
| macOS 15（Sequoia）／14（Sonoma） | ✅ 可裝可打字 | ❌ 無 AFM（框架需 macOS 26.0+） |
| macOS 13 及更舊 | ❌ 不支援 | ❌ |

- **AFM** = Apple Foundation Models：蘋果內建於 macOS 26+ 的本機小語言模型。「AFM 停頓補全」即打字停頓、組字已空時呼叫它依你最近打的這幾句話（最多 64 字，不存檔）續寫或建議下一句；本機離線、不需 API key，設定 → 聯想開啟才生效（預設關）。舊系統（<26）無此框架，AFM 不生效但打字不受影響；需要 AI 續寫可到設定 → AI 自行載入 API key（OpenAI 相容端點，key 存鑰匙圈、不寫入檔案）或 CLI／Hermes 本機 agent。
- 舊版 macOS（13 及更舊）不相容：需 macOS 14 以上才能安裝；26 以下無 AFM 自動續寫（框架不存在），但打字、查碼、繁簡轉換不受影響。
- **系統翻譯 `,,TR`**：需 macOS 26 以上與系統已安裝的語言包（不自動下載、不上傳）；macOS 14／15 仍可安裝並使用其他功能，執行 `,,TR` 會提示版本不足。剪貼簿只有圖片時，`,,TR` 會先以本機 Apple Vision OCR 辨識再翻譯（圖片 OCR 使用本機 Apple Vision，macOS 14 以上可用）。

## 安裝

### 方式一：DMG 安裝包（推薦）

從 [Releases](https://github.com/FakeRocket543/yabomish/releases) 下載（檔名帶版號，如 `Yabomish-0.5.16.dmg`）；DMG 與內含 App 以 Developer ID 簽署並經 Apple 公證、staple：

| 安裝包 | 內容 | 聯想語料 |
|--------|------|------------|
| **Yabomish-\<版號\>.dmg** | 輸入法＋設定程式（`/Applications/YabomishPrefs.app`）＋完整功能 | **首次精靈引導選擇**：基本款約 15MB／全量約 100MB（含 28 部專業詞典）／暫不使用，之後可在設定改 |
| **Yabomish-\<版號\>-nano.dmg** | 輸入法＋nano 專用設定程式（同一 codebase 的 `-DMINIMAL` 變體：無聯想，描線版圖示） | 無下載 |

雙擊安裝器（stable 為「安裝 Yabomish.app」、nano 為「安裝 Yabomish nano.app」）→ 管理員授權 → 自動安裝並重啟輸入法、自動開啟系統設定的輸入方式列表（安裝訊息繁／簡／英三語）。語料首次打字時自動下載（SHA-256 驗證，下載完成即時生效；離線時打字、查碼、繁簡轉換不受影響）。0.5.4 起 lite/full 雙包合併為單一安裝包——語料等級改由首次精靈選擇，不再是安裝時的版本抉擇。

**nano 版**以「Yabomish nano」獨立輸入法身分安裝（`/Library/Input Methods/YabomishNano.app`），與已安裝的 Yabomish 並存互不干擾、資料目錄各自獨立（`~/Library/Application Support/YabomishNano`）；無聯想語料、無網路下載——打字、查碼、繁簡轉換全離線。nano 是同一 codebase 的 `-DMINIMAL` 編譯變體＋身分替換，版號隨 stable；字表在裝置端編譯為 `.bin`，與 stable 同鏈。nano 設定程式隨包出貨，安裝至 `~/Applications/YabomishNanoPrefs.app`（使用者層、免 sudo；也可由輸入法選單「偏好設定⋯」或 `,,P` 開啟）。首次打字會引導匯入 `liu.cin`，之後可從輸入法選單「匯入字表⋯」更換、「輸出簡體中文」切換出簡體輸出、「自動送字」切換滿碼自動送字；灰階提示列「右鍵點候選窗:字級·位置調整」提醒候選窗右鍵選單。移除：`YABOMISH_NANO=1 ./yabomish.sh uninstall`。

### 方式二：原始碼安裝（開發者）

```bash
git clone https://github.com/FakeRocket543/yabomish.git && cd yabomish && ./yabomish.sh
```

先選 `1) 編譯 + 安裝`，再於語料等級選 `1) 完整`、`2) 精簡` 或 `3) 極簡`（極簡僅原始碼安裝可選，不隨 Release 發佈）：

| 模式 | 說明 | 大小 |
|------|------|------|
| `1) 完整` | 含聯想語料（28 專業詞典 + bigram/trigram + 詞庫） | ~98MB |
| `2) 精簡` | 無專業詞典，仍有成語、用語、兩岸用詞聯想 | ~18MB |
| `3) 極簡` | 無聯想、無詞庫，僅打字＋查碼＋繁簡轉換＋字頻排序 | ~2MB |
| nano（`./yabomish.sh build nano`） | 同一 codebase 的 -DMINIMAL 變體（獨立身分、隨包附 MINIMAL 設定程式至 `~/Applications/YabomishNanoPrefs.app`；安裝 `YABOMISH_NANO=1 ./yabomish.sh install`；打包 `./tools/release.sh nano`，beta 可 `NO_DMG=1` 只出 zip） | ~2MB |

> 語料二進位檔（`*.bin`）不隨 git repo 散佈。全新 clone 執行腳本時會自動從 GitHub Release 下載對應等級的語料包（完整 ~100MB／精簡 ~15MB，SHA-256 驗證）；下載失敗（離線或 Release 尚未發佈）則退回首次打字時自動下載。極簡版為 `-DMINIMAL` 編譯、無聯想功能。極簡安裝（min）與 nano 同為 `-DMINIMAL`，差別在身分替換、是否隨 Release 發佈，及 nano 另有 MINIMAL 設定程式（極簡安裝的設定程式也是 `-DMINIMAL` 編譯、裝到 `/Applications/YabomishPrefs.app`，但語料下載跳過）。

安裝過程會：
1. 編譯輸入法（YabomishIM.app）和設定程式（YabomishPrefs.app）
2. 安裝到 `/Library/Input Methods/` 和 `/Applications/`

安裝完成後：
1. 系統設定 → 鍵盤 → 輸入方式 → 加入「Yabomish」
2. 首次切換會引導匯入 `liu.cin`
3. 匯入完成後顯示「空白鍵送字 ｜ Shift 切英文 ｜ ,,H 說明」提示

### 手動匯入字表

設定程式 → 輸入 → 選擇「使用中字表」（嘸蝦米／倉頡三代／倉頡五代／倉頡速成）→ 匯入字表⋯ → 選擇對應 `.cin`（裝置端編譯為 `.bin`，不上傳、不外流）。各字表使用獨立檔案，匯入倉頡不會覆蓋 `liu.cin`；字表皆由使用者自備，不內建、不打包，四碼快捷碼等嘸蝦米特化功能仍待依字表調整。

## 快速參考

| 操作 | 按鍵 |
|------|------|
| 送字 | 空白鍵 |
| 選字 | 1–9 |
| 補碼 | `v`/`r`/`s`/`f`（第 2–5 候選） |
| 萬用碼 | `*`（Shift+8） |
| 候選中插符號/數字 | Shift+數字列（預設符號 `!@#$%`，可改數字） |
| 頓號 | `vv` + 空白鍵 |
| 中英切換 | 快按 Shift；切換時交接尚未送出的組字緩衝（中文一般字根→英文字面；英文聯想前綴→中文組字），`,,`／PIN／特殊模式照舊清除；切換鍵可改 Caps Lock／兩者皆可／關閉（設定 → 切換） |
| 暫時英文 | 按住 Shift |
| 全型模式 | Shift+Space 切換（全型模式下數字→０–９、Space→全型空格、英文模式字母→ａ–ｚ／Ａ–Ｚ；`,,` + Space 直接全型空格） |
| 命令模式 | `,,` + 命令碼 + Space |
| 系統翻譯 | `,,TR`（複製文字或圖片；目標設定在 設定 → 翻譯） |
| 圖片 OCR | `,,VA`（圖片辨識後套用簡繁／台灣用語轉換） |
| 注音查碼 | `,,ZH` |
| 拼音查碼 | `,,PYS` / `,,PYT` |
| 同音字 | `,,TO` |
| 查字歷史 | `,,LH`（檢視）／`,,RH`（清除） |
| 打開設定程式 | `,,P` |
| 固定窗歸位 | `,,RP` |
| 送出原始碼 | Enter（純聯想顯示時＝收提示並換行，不代選） |

完整使用說明見 [docs/usage.md](docs/usage.md)。

## 已知限制

- **AFM 英文續寫／中英分色** — AFM 語言已跟隨中英模式並有 `AFMLanguage` 回歸測試（英文模式一律英文，中文模式依語境尾端判定）；模型端輸出品質仍建議人工實測。中文模式標點/數字直送不記入 AFM 語境（刻意），純中文語境觸發護欄時靜默丟棄
- （原 macOS 27 menubar 佔位圖示問題已修：根因為 TIFF @2x 幀未標 144dpi，詳 CHANGELOG 0.4.1）

## 特色

### 核心引擎
- **傳統全型模式** — `Shift+Space` 切換半形／全型：全型模式下閒置數字鍵輸出全型阿拉伯數字 `０–９`、`Space` 輸出全型空白、英文模式字母輸出全型英文字母 `ａ–ｚ`／`Ａ–Ｚ`；`,,` + `Space` 仍直接輸出全型空白（見「快速參考」）
- **硬體 keyCode 對應** — Dvorak、Colemak、AZERTY 等非 QWERTY 鍵盤正常運作
- **CIN 字表裝置端編譯** — `.cin` 匯入後在裝置上編譯為 `.bin` 二進位格式（mmap zero-copy 載入）
- **安全輸入偵測** — 密碼欄位自動停用（設定 → 切換 可放行；安全期間一律不寫 log、不學習字頻）
- **安全下載與設定邊界** — 語料以 HTTPS + SHA-256 驗證，解壓只接受語料白名單檔，不覆寫 `commands.json`/AI/skill 設定；CIN 僅作資料解析並限制 100 MB／50 萬行；自訂指令風險鍵需明確 `--allow-risky`，`aiAPIKey` 只存 Keychain，Keychain 帳號與目標 Base URL 綁定。`debugMode` 會記錄部分輸入文字，僅供除錯且安全輸入期間靜音。測試覆蓋與已知風險見 [docs/security.md](docs/security.md)
- **模糊匹配** — 鄰鍵容錯，打錯一碼也能找到候選字
- **中英切換鍵可配置** — Shift（預設）／Caps Lock／兩者皆可／關閉；選 ⇪ 時系統大寫鎖定自動壓回不殘留
- **英文 Caps Lock 大小寫 HUD** — 英文模式且 Caps Lock 真正控制大寫（切換鍵為 Shift 或全都不用）時，Caps Lock 狀態變化中央顯示 `ABC`／`abc`；Shift 暫時大寫與 Caps Lock 當切換鍵時不顯示（設定 → 模式提示可關閉）
- **中英切換緩衝交接** — 快按 Shift／Caps Lock 或從輸入法選單切換時，不直接丟棄未送出的字：中文一般 CIN 字根切英文會成為英文字面；英文聯想 marked 前綴切中文會回填 CIN 組字（不超過字表最大碼長，超長保留英文字面）。`,,` 指令、`PIN:`、萬用碼與特殊模式維持照舊清除
- **中央模式提示（HUD）** — 快按 Shift／Caps Lock 切換中英時螢幕中央顯示「Yabo」／「A」；menu bar 圖示代表系統輸入方式（整個 Yabomish），不會隨輸入法內部中英模式切換。要讓 menu bar 顯示 A，請切換到系統的 ABC 英數輸入（Fn／Globe 或 Control+Space）；詳見 [docs/usage.md](docs/usage.md)〈常見問題〉
- **可選常駐模式指示器（#50／#51；#74 整合全型狀態）** — 設定 → 模式提示 → 常駐模式指示器有兩個獨立開關（可單開或兩個都開，預設皆關）：**選單列**在系統圖示旁加一個獨立炸蝦標（彩色＝中文、單色＝英文，點擊切換、不改系統炸蝦圖示）；**右下狀態窗**顯示可拖曳的炸蝦標藥丸（同樣以彩色／單色區分中文／英文；位置記憶、閒置 4 秒變淡、滑過或打字恢復、點擊切換、右鍵重設／關閉；可調圖示大小與背景透明度）。`Shift+Space` 切全型時兩者旁顯示「全」，回半形即消失；tooltip／Accessibility label 同步標示全型／半形。兩者只在 Yabomish 是目前 Input Source 時出現，切到 ABC／其他輸入法自動隱藏；可同時開啟，也不受中央 HUD 開關影響
- **英文聯想輸入** — 英文模式下依英文字典即時補全候選（設定 → 英數 可關閉，自訂詞可管理），個人詞庫隨使用學習；AFM 英文續寫（需手動開啟，預設關，見聯想輸入）與英文候選中英分色（設定 → 候選窗「英文候選」）

### 選字窗
- **游標跟隨模式** — 毛玻璃垂直列表，跟隨輸入游標（可切換橫向排列）
- **固定位置模式** — 水平列，可拖曳；**候選窗右鍵**（游標／固定兩模式皆可，觸控板可用 Control+點擊）調整對齊、透明度（只淡背景層，文字保持不透明）、字體大小（14–48pt，依模式寫入）與固定↔跟隨切換。左鍵＝選字（固定模式按住可拖曳），右鍵＝調整顯示與模式
- **字體／字色／描邊自訂** — 候選窗與模式提示共用：系統／圓體／明體／黑體／楷體、文字色、字幕式描邊（設定 → 候選窗）；英文候選可獨立覆寫字色／字體／固定窗透明度（「中英樣式一致」鎖定時全跟中文）；選鍵取候選同色降 alpha 0.55，且與候選內容空一格
- **組字字碼大小寫** — 設定 → 候選窗 → 組字顯示可選小寫 abc（預設）／大寫 ABC；只改變中文組字的顯示（游標模式底線組字與固定窗 `[abc]` 前綴），不影響實際輸入、選字、查表、字頻學習或英文大小寫
- **視覺效果等級** — 「完整」在 macOS 26+ 啟用 Liquid Glass；「無」改純色不透明底（設定 → 介面）
- **多螢幕支援** — 自動偵測所在螢幕，GPU 終端無效座標時 fallback 固定模式
- **全螢幕 App 相容** — tmux/Ghostty 中正常顯示
- **VoiceOver 無障礙** — 候選字窗支援螢幕朗讀
- **高對比模式** — 候選字加粗＋文字陰影（設定程式開啟）

### 翻譯與圖片 OCR

- **系統翻譯 `,,TR`** — 使用 macOS 26+ 的系統本機翻譯（Translation.framework）翻譯剪貼簿文字；剪貼簿只有圖片時會先以本機 Apple Vision OCR 辨識再翻譯，文字與圖片同時存在時文字優先。支援 12 種常用目標語言與自定義 `,,TR<別名>`，可加語言後綴單次指定；不自動下載語言包、不上傳；上限 1500 字、逾時 30 秒，長文（超過 400 字）自動分段翻譯並持續顯示進度
- **圖片 OCR `,,VA`** — 剪貼簿沒有文字但有圖片時，以 Apple Vision 辨識繁中／簡中／英文，再套用簡繁與台灣用語轉換；辨識期間持續顯示進度 HUD，完成／失敗提示停留 3 秒
- **安全交付** — 來源文字／辨識結果 **≤200 字且 1 秒內完成**、焦點／游標（選取範圍）／剪貼簿未變且不在組字中，才自動貼上；超過 200 字、耗時超過 1 秒或任一狀態變更時結果放入剪貼簿，按 `Cmd+V` 貼上（或 `,,V`）；中途剪貼簿已變更則保留新內容、不覆寫也不貼上

### 音效
- **可選打字機按鍵音（#71）與錯誤提示音（#72）** — 設定 → 介面可分別開啟：打字機音效在按鍵落下即播放（每按鍵一次，包含組字碼與選字鍵；同一鍵固定音色，字母與數字依實體鍵碼固定對應敲擊音，標點有獨立短音；空白、退格、換行各有獨立聲音，不計數、不播行尾鈴）；錯誤提示音只在需要提醒的失敗（翻譯／OCR、`,,V` 系列無文字／無圖片、`,,AI`／一鍵指令／`commands.json` 自訂指令）播放，不針對一般打錯、未知命令或組字中按鍵。兩者預設關閉、可調音量與試聽；音效以背景預載低延遲引擎播放，但啟用期間引擎常駐（約 2–3% 單核 CPU）且輸出裝置有延遲，高速打字者若覺節奏干擾建議關閉；Cmd／Control／Option 組合鍵、修飾鍵、功能鍵、Esc／Tab／方向鍵、自動重複、安全輸入欄位與系統靜音不出聲；AAC 素材全部源自 CC0 錄音（13 個 `.m4a`，約 39 KB），出處見 `docs/licenses/sounds.md`

### 輸入模式（`,,` 命令系統）

輸入 `,,` + 命令碼 + 空白鍵觸發：

| 命令 | 模式 |
|------|------|
| `,,T` | 繁中（預設） |
| `,,S` | 簡中 |
| `,,SP` | 速打（僅最短碼） |
| `,,SL` | 慢打（僅最長碼） |
| `,,TS` | 繁→簡轉換 |
| `,,ST` | 簡→繁轉換 |
| `,,J` | 日文假名 |
| `,,ZH` | 注音查碼 |
| `,,PYS` | 拼音查碼（簡體） |
| `,,PYT` | 拼音查碼（繁體） |
| `,,TO` | 同音字查詢模式 |
| `,,RS` | 重置字頻統計 |
| `,,LH` | 查字歷史（反查選字記錄） |
| `,,RH` | 清除查字歷史 |
| `,,RL` | 重載字表＋擴充表＋自訂指令＋snippets |
| `,,RP` | 固定窗歸位中央（重置拖拉偏移；碰撞迴避見 設定 → 候選窗） |
| `,,PIN` | 固定同碼字排序 |
| `,,UNPINx` | 解除碼 x 的固定排序 |
| `,,C` | 顯示當前模式 |
| `,,B` | 切回上一個 app |
| `,,F` | 切回下一個 app |
| `,,P` | 打開設定程式 |
| `,,SG` | 聯想開關 |
| `,,FM` | AFM 補句快速開關（切換 AFM 停頓補全，不需進設定） |
| `,,Xxx` | 語境切換（預設：df/tw/ch/tc） |
| `,,XS` | 儲存當前語境 |
| `,,XI` | 顯示當前語境 |
| `,,XRS` | 重置語境（= ,,XDF） |
| `,,AI` | AI 獨立輸入窗(Enter 送出)/`,,AI〈prompt〉` 直送到游標處（後端於設定→AI 選：本機指令預設 `fm`/API 端點/已存端點/本機 agent；首進分頁有偵測精靈） |
| `,,SUM` | 內建摘要：把剪貼簿文字送 AI 摘要成三行重點（預設繁體中文）；`sumtw`／`sumus`／`sumjp` 三語範本可在 設定 → AI → 一鍵指令 按「匯入預設範本」後自訂，尚未匯入時也以內建 prompt 提供 |
| `,,AFM〈文字〉` / `,,AFMR` | AFM 會話語境（記憶體保存、不存檔、切 app 即失效，上限 60 字）：`,,AFM〈文字〉` + Enter 設定語境、`,,AFMR` 回預設；單打 `,,AFM` 僅顯示用法說明（toast），不清除語境；中文語境請經浮動窗貼上 |
| `,,INSG`/`,,PR` | 自訂 preset prompt(commands.json `type:"preset"`):key 即指令 `,,INSG〈補打〉` 直啟、`,,PR` 開選單;`{clip}`=剪貼簿、`{input}`=補打；每列可綁專屬 AI 來源（設定→AI 一鍵指令），13 組內建技能可「匯入預設範本」（含摘要 `sum`／`sumtw`／`sumus`／`sumjp`）。AI 分頁「已存端點」可從服務商目錄新增、每列「套用為連線」原子搬移 URL/model/key、「存為端點…」複製預設連線 |
| `,,H` | 命令說明 |
| `,,V` | 貼上純文字（去格式）——0.55 秒後自動還原剪貼簿 |
| `,,VT` | 貼上簡→繁（純字形，同樣自動還原） |
| `,,VS` | 貼上繁→簡（台灣用語→大陸用語，`計程車兵`→`的士兵`；同樣自動還原） |
| `,,VA` | 自動判斷剪貼簿語言：簡體→繁體（含台灣用語：`軟體`／`滑鼠`／`網路`／`記憶體`／`計程車`；`的士兵` 不誤轉），其他／混排原樣（同樣自動還原）；剪貼簿只有圖片時改以 Apple Vision OCR 辨識後套用同樣轉換；辨識期間持續顯示進度、完成／失敗提示停留 3 秒；來源 ≤200 字且 1 秒內完成、焦點／游標／剪貼簿未變且不在組字中才自動貼上，否則放剪貼簿並按 `Cmd+V` 貼上（或 `,,V`） |
| `,,TR` | 用 macOS 26+ 系統本機翻譯（Translation framework）翻譯剪貼簿文字；剪貼簿只有圖片時先以 Apple Vision OCR 辨識（zh-Hant／zh-Hans／en-US）再翻譯，文字與圖片同時存在時文字優先；預設目標語言在 設定 → 翻譯 → 系統翻譯 選（預設繁體中文），亦可寫成 `,,TRen`／`TRus`／`TRtw`／`TRcn`／`TRja` 單次指定目標；設定 → 翻譯 → 自定義翻譯指令 可新增 `,,TR<別名>` 別名（不自動下載語言包、不上傳；上限 1500 字）；長文（>400 字）分段翻譯並顯示進度；來源 >200 字、耗時 >1 秒或焦點／游標／剪貼簿變更、組字中時放剪貼簿，按 `Cmd+V` 貼上（或 `,,V`） |

### 聯想輸入

三層架構，送字後自動建議下一個字／詞：

1. **詞級語料** — 可切換萌典（教育部辭典）、維基百科斷詞、新聞斷詞
2. **詞庫** — 12 一般詞庫（NER 詞組、萌典詞組、成語、晶晶體、中國流行語、歇後語、台灣俗諺、客語辭典、台灣地名、學科術語、韓語漢字詞、日本熟語）＋ 28 個專業詞典（資訊、商業、醫學、法律⋯⋯，資料來源為樂詞網 NAER＋維基百科）
3. **字級聯想** — bigram / trigram 預測下一字

- 聯想層順序可拖拉調整（詞級語料／詞庫／字級聯想／Emoji 卡；Emoji 卡可關閉或移到最前）
- 詞庫可逐一啟用／停用，拖拉調整優先順序
- 晶晶體（台式中英夾雜）為獨立聯想池
- Emoji 聯想（依前一字自動建議；卡片可調排序或關閉）
- 虛詞結尾自動停止聯想
- **聯想候選窗停留秒數（預設 6 秒，0＝不清除）** — 設定 → 聯想 → 聯想輸入 可調 0–10 秒滑桿（0＝不清除）；只影響一般聯想與英文 next-word，與 AFM 分開
- **AFM 停頓補全（自動成句，預設關；獨立於聯想輸入）** — 設定 → 聯想 → 「AFM 停頓補全」開啟後，停頓 0.5–10 秒滑桿（預設 1.2 秒；保留 0.6／1.2／2.0 預設按鈕）且組字已空時，系統小模型（Apple Foundation Models，本機運行）依你最近打的這幾句話（最多 64 字）續寫或建議下一句開頭（12 字內），候選以聯想列顯示、數字鍵選用；也可輸入 `,,FM` 快速關閉／開啟 AFM 補句（不需進設定）；候選數 1–3 條（預設 2），「AFM 下一句建議」開啟時改建議下一句開頭；AFM 建議顯示秒數 0–10 秒滑桿、0＝不清除（預設 6 秒；保留 不清除／3／6／10 預設按鈕；只影響 AFM）；退格刪至空字時 30 秒內重顯快取（設計受 pi／omp agent 的 next prompt 模組啟發）。**AFM 英文續寫**（預設關）：英數模式預設不觸發，開啟後停頓且組字已空時改以英文續寫（40 字內詞界截斷），詞中不搶英文聯想候選窗；英文送字補記帳使混打語境完整。語言跟隨輸入模式：英文模式一律英文（不因前文中文回落），中文模式依語境尾端判定；切換模式會清掉舊語言 ghost 並重新排程。密碼/安全欄位永不觸發、顯示或快取。需 macOS 26 以上；MINIMAL 變體（極簡安裝與 nano）不含。未開啟時零行為變化

### 智慧排序
- **Unigram** — 字頻學習（SQLite，每 500 次自動 decay）
- **Bigram** — 自適應 stupid backoff（bigram 命中用機率，未命中 fallback unigram × α，α 根據 session 內命中率自動調整）
- **Trigram** — 複合鍵 `prev2|prev1` 存入 bigram 表
- **固定排序** — `,,PIN` 指定同碼字的固定順序，不受 decay 影響
- **用詞習慣** — 臺灣用詞 / 中式用詞切換（NAER 兩岸對照表），對側用詞降權

### 其他輸入功能
- **萬用碼** `*`（Shift+8）— prefix 預過濾加速
- **補碼** `v`/`r`/`s`/`f` — 選第 2–5 候選字
- **滿碼自動送字** — 可選，碼打滿且唯一候選時自動送出
- **`'` `;` `/` 直送** — 空閒時不攔截，方便寫程式和 slash command
- **標點配對** — 打「自動補」（可選，macOS 預設關）
- **同音字自動退出** — 可選，預設關閉。同音字查詢選字後自動退出同音字模式，關閉時則須再次輸入 `,,TO` 離開（設定程式「輸入」頁開啟）

### 擴充表系統
- `~/Library/Application Support/Yabomish/tables/*.txt` — tab-separated `編碼<Tab>內容`
- 修改後打 `,,RL` + Space 即時重載
- 支援 iCloud 同步資料夾共用

### 自訂指令（commands.json）

`~/Library/Application Support/Yabomish/commands.json` 可定義 `,,` 開頭的自訂指令：

```json
{
  "sf": { "type": "open", "app": "Safari" },
  "gh": { "type": "open", "app": "Ghostty" },
  "ss": { "type": "shell", "run": "screencapture -x ~/Desktop/shot-$(date +%s).png" }
}
```

- `open` — 開啟/切換到指定 app
- `shell` — 執行任意 shell 命令（5 秒超時）
- `,,RL` 重載字表時一併重載擴充表、自訂指令與 snippets
- 內建指令與模式碼優先於自訂條目。`pr`、`ai` 開頭的完整名稱若精確命中 text、shell、open、hermes 條目，該條目先執行；`x`、`unpin`、`afm`、`tr` 開頭的名稱永遠由內建處理（`afm` 為 AFM 會話語境、`tr` 為翻譯指令保留）。

## 設定程式（YabomishPrefs.app）

獨立 GUI 設定 App，採 macOS 系統設定式側邊欄（支援搜尋設定項目）；側邊欄順序為 輸入 → 翻譯 → 切換 → 模式提示 → 英數 → 聯想 → 一般詞庫 → 專業詞庫 → 快捷碼 → 候選窗 → 介面 → AI → 說明 → 關於。

**運作邏輯**：設定程式與輸入法共用同一個 UserDefaults suite（stable `com.yabomishim.inputmethod.YabomishIM`；dev／nano 各自獨立 suite），不另存副本。每個 setter 寫入後會 `postChange()` 廣播 `com.yabomish.prefsChanged`，IM 立刻重讀偏好快照，AppDelegate 再以 0.5 秒去抖重載詞庫與自訂指令；IM 端 `,,SG`／`,,FM`／語境等修改也會反向廣播讓開著的設定視窗重讀。因此 **GUI 與 `tools/yabomishctl.py` 改完即時生效、不用重啟**；若用 `defaults write` 直接改，必須重啟 IM 或自行補發通知。父開關關閉只把子項灰階停用、保留原值；「顯示模式提示」則是執行期 HUD 總開關：關閉只停用模式切換／特殊模式進出／英文 Caps Lock `ABC`／`abc`／切入提示，**指令回饋、錯誤訊息、拆碼提示、密碼欄位提示、首次使用提示、語料下載狀態與 LLM 結果仍會顯示**。

- **輸入** — 匯入字表、自動送字、拆碼提示、同音多讀、同音字自動退出、鄰鍵容錯、標點配對、Shift＋數字鍵輸出、固定同碼字排序、查字歷史（檢視／CSV 匯出／清除）
- **翻譯** — 系統翻譯目標語言（12 種常用語言）、自定義 `,,TR<別名>` 指令（別名、常用或自訂 BCP-47 目標、驗證與覆蓋提示）、`,,TR` 後綴速查與完整使用說明（含 `Cmd+V`／`,,V` 貼上、剪貼簿保護與 OCR）
- **切換** — 中英切換鍵四選（Shift／Caps Lock／兩者／關閉）、啟用時輸入模式四檔（記住各 app／全域共用／一律重置中文／一律重置英文；全域＝全機單一中英模式，最後切換者贏；記住各 app 時 per-app 記憶跨重開機有效）、密碼欄位放行選項
- **英數** — 英文聯想輸入、英文接續預測（預設開）、英文候選窗位置（跟隨游標／固定位置／同中文設定）、自訂詞管理
- **聯想** — 聯想輸入（「聯想候選窗停留秒數」0–10 秒滑桿＋不清除，預設 6 秒，0＝不清除；只套用一般聯想與英文 next-word）、聯想語料三選（基本款／全量／暫不用）、方向鍵瀏覽聯想候選（預設開）、聯想預先反白（預設關）、語境切換器、用詞習慣、聯想層順序拖拉、詞級語料來源切換；AFM 停頓補全（獨立於聯想輸入，預設關）與下一句建議、AFM 英文續寫（預設關）、候選數（1–3）、停頓秒數（0.5–10 秒滑桿，預設按鈕 0.6／1.2／2.0）、AFM 建議顯示秒數（0–10 秒滑桿＋不清除，預設 6 秒；只影響 AFM）；nano 設定程式無聯想／一般詞庫／專業詞庫／AI 四頁（MINIMAL 分頁排除）
- **一般詞庫／專業詞庫** — 詞庫啟用與排序、28 專業詞典分類管理
- **快捷碼**：空碼綁定自訂文字／指令，固定 4 碼；新增與匯入時自動檢查碼長度、字表、一鍵指令與其他指令的衝突
- **候選窗** — 選字窗位置（含 demo 預覽）、字型大小（游標／固定各一家）、字體（系統／圓體／明體／黑體／楷體）、字色、描邊與描邊色（與中央模式提示共用）、英文候選（中英樣式一致鎖定與逐項覆寫）、組字顯示（字碼大小寫小寫 abc／大寫 ABC，僅顯示＋即時預覽）、固定窗背景（透明度／對齊／垂直偏移／碰撞迴避／抬升間隙，貼底輸入不再被遮住）、橫向候選、高對比、拇指提示
- **模式提示** — 顯示模式提示總開關（中英切換、特殊模式進出、英文 Caps Lock 大小寫 abc／ABC、切入提示；指令回饋、錯誤訊息、拆碼提示、密碼欄位提示、首次使用提示、語料下載與 LLM 結果不受影響）、中央 HUD 字級與透明度、常駐模式指示器（選單列獨立炸蝦標與右下狀態窗可獨立勾選、也可同時開啟；炸蝦標以彩色／單色區分中文／英文，右下可調圖示大小與背景透明度，並可重設位置）
- **介面** — 介面外觀三態（自動/淺色/深色）、視覺效果等級（Liquid Glass 完整／無）、可選打字機按鍵音（音量／試聽）、可選錯誤提示音（音量／試聽）、除錯記錄開關
- **說明** — 設定關聯圖（圖解＋可折疊文字樹，父開關關閉時子項灰階）、情境 FAQ、快速模版對照、使用方法、快捷鍵速查、重新執行啟動精靈
- **關於** — 版本與建置編號、回報問題、語料來源與授權（含炸蝦圖示 Twemoji CC-BY 4.0 署名與 CC0 音效素材）、同步資料夾、原始碼連結
- **AI**：一鍵指令（觸發碼、名稱、樣板、AI 來源）、預設 API 連線、已存端點、設定精靈、設定包匯入匯出。設定程式把 API key 存在 macOS 鑰匙圈，不寫入 ai-endpoints.json。觸發碼與空碼規則見 [docs/usage.md](docs/usage.md)

| 輸入 | 翻譯 | 切換 |
|:---:|:---:|:---:|
| ![輸入](docs/images/prefs-input.webp) | ![翻譯](docs/images/prefs-translation.webp) | ![切換](docs/images/prefs-switching.webp) |

| 模式提示 | 英數 | 聯想 |
|:---:|:---:|:---:|
| ![模式提示](docs/images/prefs-toast.webp) | ![英數](docs/images/prefs-english.webp) | ![聯想](docs/images/prefs-suggest.webp) |

| 一般詞庫 | 專業詞庫（28 本） | 快捷碼 |
|:---:|:---:|:---:|
| ![一般詞庫](docs/images/prefs-general-domains.webp) | ![專業詞庫](docs/images/prefs-pro-domains.webp) | ![快捷碼](docs/images/prefs-shortcuts.webp) |

| 候選窗 | 介面 | AI |
|:---:|:---:|:---:|
| ![候選窗](docs/images/prefs-candidate.webp) | ![介面](docs/images/prefs-appearance.webp) | ![AI](docs/images/prefs-ai.webp) |

| 說明 | 關於 |
|:---:|:---:|
| ![說明](docs/images/prefs-help.webp) | ![關於](docs/images/prefs-about.webp) |

首次開啟有四頁引導（匯入字表 → 加入輸入方式 → 首次設定 → 常用快捷鍵）：第三頁提供快速模版（傳統純粹／推薦／文書工作）並可直接決定聯想語料（基本款／全量／暫不用）、AFM 停頓補全（macOS 26+）、中英切換鍵、聯想輸入與方向鍵瀏覽行為，不必事後翻設定；找不到輸入法時才需登出再登入。之後可在「說明」頁按「重新執行啟動精靈」重看。

## YabomishDev 實驗變體（開發者）

想試新功能又不影響日常使用的正式版：

```bash
YABOMISH_DEV=1 ./yabomish.sh build    # 建置 dev 變體
YABOMISH_DEV=1 ./yabomish.sh install  # 安裝到 ~/Library/Input Methods（免 sudo）
./yabomish.sh rollback                # stable 還原上一版
YABOMISH_DEV=1 ./yabomish.sh rollback # dev 還原
```

- 獨立 bundle ID（`…YabomishIMDev`）、資料目錄（`~/Library/Application Support/YabomishDev`）、偏好 suite — 與 stable 完全隔離
- Dock/Finder 圖示為黑剪影（stable 為彩色炸蝦）；輸入來源（menu bar）圖示為 β 徽章（stable 為彩色炸蝦），固定代表輸入方式，不隨中英模式切換
- 偏好程式為 `~/Applications/YabomishDevPrefs.app`，自動指向 dev suite
- 進階：`YABOMISH_APP`／`YABOMISH_BID` 可再派生更多測試變體
- install 一律保留上一版為 `.prev`，`rollback` 雙向還原

## 移除

```bash
cd yabomish && ./yabomish.sh
```

選擇 `5) 移除 Yabomish`。

## 資料路徑

`~/Library/Application Support/Yabomish/`：

| 檔案 | 說明 |
|------|------|
| `liu.cin` | 嘸蝦米字表（使用者匯入） |
| `liu.bin` | 編譯後的二進位字表 |
| `freq.db` | 字頻學習資料（SQLite WAL） |
| `tables/` | 擴充表資料夾 |
| `tables/user_shortcuts.txt` | 使用者自訂快捷碼 |
| `commands.json` | 自訂 `,,` 指令設定檔 |
| `ai-endpoints.json` | 已存 AI 端點（API key 存鑰匙圈，不寫入檔案） |
| `user_english_dict.json` | 英文自訂詞 |
| `user_snippets.json` | 使用者 snippets |
| `contexts/` | 語境切換 profile |
| `freq.json` | 字頻快照（僅 syncFolder 同步目錄；見下註） |
| `debug.log` | Debug 日誌（開啟時） |

> `freq.json` 字頻快照只在 syncFolder 同步目錄讀寫，不在上述 Application Support 目錄內。

## 資料來源

| 資料 | 來源 | 授權 |
|------|------|------|
| 注音對照表 | [威注音 VanguardLexicon](https://atomgit.com/vChewing/vChewing-VanguardLexicon) | MIT |
| 拼音對照表 | 由注音對照表推導（`tools/gen_pinyin_data.py`） | MIT（同源） |
| 繁簡對照表 | [OpenCC](https://github.com/BYVoid/OpenCC) | Apache 2.0 |
| 成語 | 教育部成語典 | 政府開放資料 |
| 萌典詞組 | [萌典](https://www.moedict.tw/)／[g0v/moedict-data](https://github.com/g0v/moedict-data)（教育部國語辭典） | CC0 |
| NER 詞組 | 中文維基百科＋[ckip-transformers](https://github.com/ckiplab/ckip-transformers) | CC-BY-SA 3.0 |
| 台灣俗諺 | [教育部台灣閩南語常用詞辭典](https://sutian.moe.edu.tw/) | 政府開放資料 |
| 客語辭典 | [教育部臺灣客語辭典](https://hakkadict.moe.edu.tw/)（六腔） | 政府開放資料 |
| 台灣地名 | [教育部本土語言標注臺灣地名](https://language.moe.gov.tw/) | CC-BY 3.0 TW |
| 台語學科 | [教育部臺灣台語學科術語](https://stti.moe.edu.tw/) | CC-BY 3.0 TW |
| 兩岸用詞對照 | [國家教育研究院 樂詞網](https://terms.naer.edu.tw/) | 政府開放資料 |
| 專業詞典 ×28 | [國家教育研究院 樂詞網](https://terms.naer.edu.tw/) | 政府開放資料 |
| 歇後語 | [chinese-xinhua](https://github.com/pwxcoo/chinese-xinhua) | MIT |
| 韓語漢字詞 | [Kengdic](https://github.com/garfieldnate/kengdic) | MPL 2.0 / LGPL 2.0+ |
| 日本熟語 | MDict 日語辭典資料抽取四字熟語（去重整理） | 衍生整理 |
| 晶晶體 | 自建（台灣社群中英夾雜用語觀察） | 自建 |
| 中式流行語 | 網路整理（簡體→繁體轉換） | 整理 |
| 維基語料 | 中文維基百科 zhwiki dump | CC-BY-SA 3.0 |
| 新聞詞頻 | 國家教育研究院 新聞語料庫 | 政府開放資料 |
| 萌典字頻 | [萌典](https://www.moedict.tw/) | CC0 |
| 英文詞組聯想 | Leipzig Corpora Collection（© Universität Leipzig / Sächsische Akademie der Wissenschaften / InfAI;Goldhahn et al. LREC 2012）+ Tatoeba 口語句 | CC BY 4.0 + CC BY 2.0 |
| 英文常用詞表（前綴補全） | Tatoeba eng_sentences.tsv 頻率統計 | CC BY 2.0 |
| Emoji | [Unicode CLDR](https://cldr.unicode.org/) | Unicode License |
 | App 圖示（icns） | [Twemoji](https://twemoji.twitter.com/) fried-shrimp（鏡像・加深底改作） | CC-BY 4.0（署名見 `NOTICE`） |
 | 音效（打字機／錯誤提示） | BigSoundBank（Joseph SARDIN）、Freesound 801118（nvmbky）、Chosic、OpenGameArt（EZduzziteh）；SoundType 前處理 | CC0 1.0；SoundType MIT（見 `docs/licenses/sounds.md`） |

明碼語料及各自的授權、格式、build 指令詳見 [`yabomish_data/README.md`](yabomish_data/README.md)。

## 誌謝

- 感謝 **g0v 台灣零時政府社群**與萌典貢獻者，讓教育部辭典資料得以機器可讀的形式流通
- 感謝 **國家教育研究院（樂詞網／新聞語料庫）** 與**教育部**各辭典計畫（閩南語、客語、成語典、學科術語）的開放資料
- 感謝開源計畫 **OpenCC**、**vChewing／VanguardLexicon**、**Kengdic**、**chinese-xinhua**、**ckip-transformers** 的維護者
- 感謝貢獻者 [@plateaukao](https://github.com/plateaukao)（Daniel Kao，游標選字窗寬度自動縮放）、[@jackyhuang72](https://github.com/jackyhuang72)（注音鍵位映射修正）
- **商標與字表聲明**：「嘸蝦米輸入法」為行易有限公司之產品與商標；本專案**不散布任何嘸蝦米官方拆碼表**，使用者須自備合法取得之 `liu.cin` 字表檔

## 架構

<details>
<summary>展開看程式碼架構</summary>

```
YabomishIM/Sources/
├── AppDelegate.swift              # IMKServer 啟動
├── YabomishInputController.swift  # IMK 生命週期入口、宿主狀態與協調器組裝
├── InputKeyMap.swift              # 實體鍵碼／注音／拼音鍵盤映射
├── InputKeyRouter.swift           # 按鍵路由（英文／Shift／注音／拼音／特殊鍵）
├── InputCursorLocator.swift       # 候選窗游標定位
├── InputEngineEventHandler.swift  # InputEngine delegate／候選窗／貼上事件
├── AFMCompletionCoordinator.swift # AFM 停頓補全
├── LLMCommandCoordinator.swift    # ,,AI／LLM 指令流程
├── EnglishSuggestionCoordinator.swift # 英文聯想與 next-word
├── ClipboardActionCoordinators.swift  # ,,TR 翻譯／,,VA OCR 非同步流程
├── SoundEffectPlayer.swift        # 打字機／錯誤提示音播放（AAC）
├── HUDToastPresenter.swift        # 模式／進度／結果 HUD
├── ModeIndicatorUI.swift          # 選單列／右下常駐模式指示器
├── CINImportCoordinator.swift     # 字表匯入流程
├── CINTable.swift                 # CIN 字表載入（mmap .bin + text fallback）
├── CandidatePanel.swift           # 選字窗本體（狀態／公開 API）
├── CandidatePanelStyle.swift      # 選字窗字體／樣式快取
├── CandidatePanel+*.swift         # 外觀、游標／固定佈局、滑鼠與右鍵互動
├── FreqTracker.swift              # 字頻學習 facade（佇列／快取）
├── FreqStore.swift                # 字頻 SQLite schema／查詢
├── FreqSync.swift                 # 字頻 JSON 遷移／syncFolder／iCloud
├── ZhuyinLookup.swift             # 注音反查 + 同音字 + 拼音查碼
├── DataDownloader.swift           # 語料下載（GitHub Release）
├── Prefs.swift                    # 偏好快照入口（Prefs+*.swift 分領域）
├── YabomishInputController+*.swift # KeyRouting／EngineDelegate／SessionMode／English／AFM／LLM adapters
├── DomainOrderManager.swift       # 詞庫排序管理
├── DebugLog.swift                 # Debug 日誌
└── Shared/                        # macOS / iOS 共用引擎
    ├── InputEngine.swift          # 輸入引擎（狀態機、命令派送入口）
    ├── CommaCommandDispatcher.swift # ,, 指令派送與優先序
    ├── ReverseLookupModes.swift   # 注音／拼音／同音字模式
    ├── TranslationSupport.swift   # 翻譯目標／自定義指令／分段
    ├── SoundEffectPolicy.swift    # 音效按鍵對應／固定鍵音／debounce
    ├── SystemTranslationService.swift # macOS Translation.framework
    ├── ClipboardDeliveryPolicy.swift # 翻譯／OCR 交付決策
    ├── ClipboardOCR.swift         # Apple Vision 圖片 OCR
    ├── ClipboardProcessor.swift   # 剪貼簿簡繁／台灣用語轉換
    ├── SuggestionEngine.swift     # 三層聯想建議
    ├── CandidateRanker.swift      # 候選字排序（字頻 + bigram + 用詞習慣）
    ├── WikiCorpus.swift           # 語料查詢（trigram、NER、詞庫、emoji）
    ├── BigramSuggest.swift        # 字級 bigram 建議（mmap .bin）
    ├── CINCompiler.swift          # .cin → .bin 裝置端編譯
    ├── IMEPreferences.swift       # 偏好設定協定（可注入測試替身）
    ├── MemoryBudget.swift         # 記憶體預算管理（iOS 60MB 限制）
    └── Constants.swift            # 路徑常數（App Group / Application Support）

YabomishPrefs/Sources/             # 獨立設定程式（SwiftUI）
├── main.swift                     # 設定視窗與 View 選單
├── ContentView.swift              # 側邊欄、搜尋索引與頁面內容
├── PrefsPage.swift                # 14 頁路由（MINIMAL 排除聯想/一般詞庫/專業詞庫/AI）
├── PrefsStore.swift               # @Observable UserDefaults 入口（PrefsStore+*.swift 分領域）
├── SettingsForm.swift             # SettingsPage／SettingsSection 等共用元件
├── InputTab.swift                 # 匯入字表、自動送字、輸入功能開關
├── TranslationTab.swift           # 系統翻譯、使用說明、自定義指令、後綴速查
├── TranslationCommandsSection.swift # ,,TR<別名> 編輯器
├── SuggestionTab.swift            # 聯想開關、AFM、層序、語境（#if !MINIMAL）
├── ShortcutTab.swift              # 空碼快捷碼綁定、匯入匯出
├── CandidateTab.swift             # 選字窗位置/字型/英文候選/拇指提示
├── InterfaceTab.swift             # 外觀三態、視覺效果、音效（打字機／錯誤）、除錯記錄
├── ToastTab.swift                 # 模式提示與常駐模式指示器
├── DomainsTab.swift               # 一般/專業詞庫管理（#if !MINIMAL）
├── AITab.swift（＋AITab+*.swift） # AI 設定、端點、preset、精靈
├── HelpTab.swift                  # 使用方法＋快捷鍵速查＋語料授權＋AI 助手 skill 引導
├── SoundPreviewPlayer.swift       # 設定程式音效試聽（AAC）
├── WelcomeView.swift              # 首次使用引導
├── Typo.swift                     # 設計 token（字型、色彩、SectionDivider）
├── PinnedOrderSection.swift       # 固定同碼字排序 UI
└── DomainData.swift               # 詞庫定義（12 一般 + 28 專業）

tools/                             # 知識挖掘 Pipeline
├── wiki_ngram_pipeline.py         # 維基 → ckip 斷詞 → n-gram 統計
├── wiki_ner_pipeline.py           # 維基 → ckip NER → 實體抽取
├── wiki_kg_pipeline.py            # NER × 條目標題 → 知識圖譜
├── wiki_word_bigram.py            # 維基 → 詞級 bigram
├── wiki_category_extract.py       # 維基分類抽取
├── build_ime_db.py                # 組裝 → yabomish_ime.db
├── build_wbmm.py                  # 詞頻 → WBMM 二進位格式
├── build_zhuyin_tables.py         # 萌典 + 字頻 → 注音候選排序
├── build_bigram_boost.py          # bigram 加權表
├── build_jingjing.py              # 晶晶體詞典
├── build_region_sets.py           # NAER 兩岸對照 → region_tw/cn.txt
├── emoji_cin_patch.py             # Emoji 擴充表
├── gen_pinyin_data.py             # 拼音對照表
├── ime_prototype.py               # 排序引擎原型測試
└── poc_char_embedding.py          # 字向量 PoC
```

</details>

## 開發者的碎碎念

<details>
<summary>點開看開發日誌（有點長）</summary>

macOS 版暫時告一段落後，因為想用 iOS 版的 Yabomish，在處理的過程中發現 iOS 一定要有聯想輸入才方便，不用一直按，於是就開始試著做做看聯想式的輸入。

一開始用萌典，但覺得萌典不是那麼貼合生活使用。於是花了四天的晚上，把中文維基百科的 dump 給拆了——從詞條開始拆解，全文也拆解成 826 個知識領域、海量的實體、bigram、trigram。

裝上去之後發現麻煩不小，維基百科的冷門詞佔比過高，會造成 Yabomish 一直在觸發長詞。多次篩選後還是覺得不夠理想，過多的知識主宰了輸入法，就算做了類似 LLM 的知識領域加權排序，依舊令人厭煩。

本來想自行爬蟲爬取，但又覺得這不是辦法。剛好看到國家教育研究院有做各大報紙的詞頻統計，這總算解決了新詞與排序的需求。

那麼一不做二不休，樂詞網也來吧。樂詞網原本是做英文專有名詞對譯中文的，會有一詞多義的情況，因此我把樂詞網的詞目重新分割，變成單純的詞典。排除一大堆刻意編成的長句後，可用性大幅提高。

最後加入的材料是晶晶體。晶晶體很煩啊——一定是某個中文動詞 + 英文 + 中文，這是一種三明治式的嵌合短句，本質上晶晶體並非詞或成語。考慮台灣大量的晶晶體使用者，收集完材料後發現，大多數都是使用「拿」「用」「再」等常見的晶晶體術式發動動詞。要做成晶晶體聯想，一定要有一字觸發——打個「再」，就能接出「再幫我 Double Confirm。」

---

我本來想說，這樣就差不多了吧。

想不到三天後，我的學生在交出作業的當下，一路在走廊上大喊：牛逼！牛逼！太牛逼了，我的土話情話對話機器人接起來了。

眼前的情境促使我開始思考，我還能做些什麼。於是開始爬取中國流行用語，結合 GitHub 上收來的不明語料，還有維基中式網路流行語頁面清理後混合編輯。也把教育部語文研究成果網中的客語、台語歇後語，以及 GitHub 上原始語料授權不明的新華詞典歇後語也端進來了。

---

整體而言，這個版本的 Yabomish 是一份結合三層語境的重排序檢索器：

- **第一層：詞級語料** — 決定你的中文輸出風格。接近簡中式用法，還是台灣繁中用法；只用萌典常見詞、新聞用詞、或是維基百科海量專有名詞。
- **第二層：詞庫** — 決定你要接上哪些文體或句典。成語、歇後語、晶晶體、中國流行語、台語客語熟語、日本熟語、韓語漢字詞。
- **第三層：專業領域** — 28 個樂詞網專業詞典。資訊、醫學、法律、電機、機械、化學、物理⋯⋯

三層順序可拖拉調整，詞庫可逐一啟停。你的文化傾向與需求，由自己來排序。

當然，你可以完全不用這些東西——精靈選「暫不用」或直接關掉聯想，想打什麼就打什麼，不會跳出聯想詞，完全不會被語料攻擊。

---

實際操作面的主要改動：

1. **Emoji 融入嘸蝦米碼** — 放棄五碼字輸出，打個「笑」就會有 🤣
2. **放棄 ;' 等功能鍵** — agent 時代，更多人需要輸入指令、操作資料庫，沒有理由還要一直切換，多按一鍵 Shift 都不值得
3. **查碼改用 ,, 命令** — 注音查碼 `,,ZH`、同音字查碼 `,,TO`、拼音查碼 `,,PYS` / `,,PYT`
4. **四碼短語擴充** — 嘸蝦米碼中沒有字佔位的四碼，可以拿來當指令或短語輸出。像我就拿來做常用的 AI prompt 指令、`sudo apt update && sudo apt upgrade`、email 地址、常用 CLI 指令。輸入法與 prompt 系統混在一起用，連 alias 都不用寫，還可以帶著走
5. **固定同碼字排序** — 全自動組字會把高頻字排前面，造成「手」「乎」互搶。最後只能新增 `,,PIN` 功能，手動鎖死排列，避免傷害蝦米族的肌肉記憶

以上，希望大家會喜歡這次的更新。野心很大，token 不夠，時間更少。若有任何 bug，請發 issue 或直接提 PR。

> 咦，那 Yabomish iOS 呢？——做了，但還沒準備好。敬請期待。

</details>

## 測試與形式驗證

- `./yabomish.sh test`：Swift 單元、controller e2e、settings CLI 與 skill workflow 測試（含 deterministic property／fuzz：`YabomishIM/Tests/test_properties.swift`）
- `./tools/verify-lean.sh`：Lean 4 驗證 `verification/lean/YabomishSpec.lean` 的三個純邏輯模型（`FullWidthInput`、`ClipboardDeliveryPolicy`、`authorizedKeyAccount`）；Lean 只作抽象規格，不證明 Swift binary 或 OS 行為，也不是執行期依賴
- 相關邊界與已知限制見 [docs/security.md](docs/security.md)

## 設定參考與 AI 助手

想自己調設定或請 AI 助手幫忙改？

- **設定參考表**：[docs/settings-reference.md](docs/settings-reference.md)（人類表格）與 [docs/settings-schema.json](docs/settings-schema.json)（機器可讀 schema）——全部 90 個設定鍵、型別、預設、允許值／範圍、依賴與敏感／風險標記（由 `tools/gen_prefs_table.py` 從原始碼生成，勿手改）
- **本機設定 CLI**：`python3 tools/yabomishctl.py schema --json`／`get`／`validate`／`set`／`apply`／`profile`／`backup`／`restore`——寫入前驗證、失敗 rollback、成功自動廣播 `com.yabomish.prefsChanged`；手動 `defaults write` 仍需補發通知或重啟 IM
- **AI 助手技能**：[skills/yabomish-settings/SKILL.md](skills/yabomish-settings/SKILL.md)——說明 CLI／schema 用法、三個 variant 的 domain 差異、6 組情境模版與常見排障；repo skill 不會自動被 omp 掃描，需以 `omp --skill=skills/yabomish-settings` 載入（或把目錄複製／連結到 agent skills 目錄）。載入後可說「用 yabomish-settings skill，幫我開啟打字機音效、音量設 60%」；agent 會先讀 schema、驗證，再以 `tools/yabomishctl.py` 寫入並廣播。設定程式「說明」頁也內建「AI 助手與本機 skill」引導。
- **Vault skill（BYOA，準備中）**：[skills/yabomish-vault/SKILL.md](skills/yabomish-vault/SKILL.md)——觸發詞 `,,vault`／`,,report`／`,,notion`；先讀 `get_selection`／`get_context`、`search_vault` 後只寫 `00-inbox/` draft（`status: draft`），圖表用 Docker `yabomish/tools`。安裝三步驟：① `npx skills add yabomish/vault`（或 agent 內 `/install yabomish-vault`）② 確認 agent 載入且本地 MCP 可連線（直接從 repo 用 `skills/yabomish-vault/`）③ `git pull`／重新安裝更新（純文字，不需重裝 App）。本地 MCP helper（#107 開發版）：`python3 tools/yabomish_mcp.py --port 8765 --vault <vault>`（localhost-only、五工具白名單、audit 0600）；Prefs 開關／App 選單生命週期與 Docker image 實測尚未完成，詳見 `docs/audits/20270102-byoa-vault-tools.md`、`docs/audits/20270102-local-mcp-and-proofreading-eval.md`；lint：`python3 tools/test_vault_skill.py -v`、`python3 tools/test_yabomish_mcp.py`。
- **Docker 工具箱（BYOA，準備中）**：[docker/tools/README.md](docker/tools/README.md)（image `yabomish/tools`，非 root、唯讀 rootfs／`--network none`／`--cap-drop ALL`、只掛 vault；`chart.py` 白名單圖表）——執行方式 `docker run --rm --read-only --cap-drop ALL --security-opt no-new-privileges --network none --memory 512m --cpus 1 --pids-limit 128 --user "$(id -u):$(id -g)" -v <vault>:/vault:rw yabomish/tools python chart.py --input /vault/00-inbox/data.csv --output /vault/attachments/chart.png`（另加 `--tmpfs /tmp:rw,nosuid,nodev,size=256m`）。Docker build／Colima 實測與 digest 釘選仍待補；lint：`python3 tools/test_docker_tools.py -q`。

**一般使用者不需要看這些**——設定程式（14 頁 GUI；nano 10 頁）、啟動精靈、說明頁的情境 FAQ 已覆蓋日常需求。

## 授權

MIT

### 商標與字表聲明

本專案與行易有限公司無任何關係。「嘸蝦米」為行易有限公司之商標；其輸入法字表（`liu.cin` 及衍生之拆碼資料）為行易公司之智慧財產，本專案**不含、不散布、亦不代為提供**任何字表內容——使用者需自行合法取得字表並於裝置端匯入。專案內建之候選字排序、聯想語料皆來自公開授權資料來源（見上表），與行易字表無關。
