# Changelog

## [Unreleased]

### 新增

- 多字表後續（#115–#118）：真實字表 env-gated 測試（行列30／大易）、`%quick`/`%quickkey` 解析與 quickCandidates API、非數字 `%endkey` 選字、space_style 4 不主動送字、動態快捷碼長度（4–字表最長碼）、WelcomeView 字表 profile Picker、`CommaCommandHelp` 動態 leader、`command_leaders.json` per-profile leader override（僅行列30／大易，衝突掃描／0600）與 InputTab 命令前綴 Menu。
- 支援大易字表（#77）：新增 `dayi` profile（`dayi.cin/.bin`、0600、active 切換）；47 鍵 composeKeys（0–9 與 `; , . / [ ] \ ` - ' =`）、`commandLeader=~~`、停用 VRSF；數字優先字根但候選窗內 `%selkey` 數字（6–9）可選字、非數字 `%selkey`（`'[]-\6789`）由 Router 支援；`CINTableStorage` 匯入前掃描命令 leader 字元衝突並拒絕；測試 1–4 碼、數字／標點字根、pending `~~` literal fallback。
- 支援行列30字表（#76）：新增 `array30` profile（`array30.cin/.bin`、0600、獨立 active 切換不覆蓋 liu.cin）；30 字根鍵 `a–z , . ; /`、`w+數字` 延伸碼在數字選字前判斷 `validNextKeys`；table-specific 命令 leader（行列30 用 `[[`，嘸蝦米／倉頡維持 `,,`）含 pending／literal fallback；解析 `%keyname`／`%selkey`／`%endkey`／`%space_style`／`%phase_auto_skip_endkey`／`%flag_disp_*`；短碼 1–5 碼測試。
- 多字表 Profile 與倉頡三代／五代／速成（#75／#78／#81）：設定 → 輸入新增「使用中字表」，可選嘸蝦米（預設）、倉頡三代、倉頡五代、倉頡速成；字表皆由使用者自備、不內建不打包；各表使用獨立 `.cin`／`.bin` 不覆蓋 `liu.cin`，`active_cin_table.txt` 記錄使用中字表（0600）。`CINTable._maxCodeLength` 改依實際碼長（支援 1–5 碼與速成 2 碼，空表保留 4 碼命令 fallback）；`,,` 命令保留；四碼快捷碼／空碼綁定的嘸蝦米假設仍待後續調整。
- AFM 系統工具與 ACP host POC（#102／#103）：新增 `tools/afm_system_tools_poc.swift`（FoundationModels Tool 呼叫計算成功，EventKit/CoreLocation/WeatherKit 能力檢查）與 `tools/acp_host_poc.swift`（omp v19.9.1 ACP initialize protocolVersion 1＋LocalAuthentication 可用）；報告 `docs/audits/20270102-afm-system-tools-poc.md`、`docs/audits/20270102-acp-host-poc.md`。
- Godclass 拆分（重構，行為不變）：`InputEngine` 1,016→789 行（抽出 delegate／WordQuickRuntime／host adapters／mode forwarders）、`InputTab` 658→180（抽出 WordQuickSettingsSection／PrefsFileImporter）、`ShortcutTab` 724→330（抽出 ShortcutFileStore／ShortcutCorpusSearch／ShortcutTab+Corpus／PrefsBinaryReader）。
- 英文 embedding 相似詞／抽換詞面 POC（#94）：新增可重現腳本 `tools/en_embedding_poc.swift` 與報告 `docs/audits/20270102-english-embedding-substitution-poc.md`（word/sentence/contextual 實測；只作候選建議、不自動替換的護欄建議）。
- 詞快拼補碼（#95）：4字排列可設 `HHHHT`（5碼）、3字可設 `HHHT`（4碼，末字尾碼），2字維持 `HTHT`，預設 `HHHH`／`HHH` 不變；`WordQuickTable` 支援 3/4/5 碼混表、`InputEngine` 前綴延後 auto-commit 與 5→4 backspace／6碼溢出；Prefs snapshot／store 保留補碼 pattern；Input 頁提供快速帶入按鈕；schema pattern regex 更新為 4/5 與 3/4；表頭 `codes3/codes4/max3/max4` 改以 3字／4字詞分組；Swift/Python 補碼表 byte-identical（289,231 碼、最大同碼 80）。
- 一般詞庫納入詞快拼（#97，`wordQuickGeneralDictEnabled` 預設關）：一般詞庫頁可啟用「詞快拼一般詞庫」，生成時納入該頁已啟用的 12 個一般詞典 WBMM 詞彙（2–4 字、字表可轉碼）並 +0.5 boost；與 adv 重疊同詞不重複加權；表頭 `general=1 general_terms=N`；schema 99→100 鍵。
- 本機 deterministic 輸入校訂提示（#89，`proofreadEnabled` 預設關）：送字後偵測連續重複字／常見虛詞雙字／相鄰重複詞，並以 `WikiCorpus.containsWord` 詞庫精確比對最新中文詞，提示「可能重複」或「詞庫查無此詞」（不自動改字、不阻塞輸入）；schema 98→99 鍵。
- 快捷碼頁「詞庫查詢」加入 `NLTokenizer` 繁中斷詞預覽（NaturalLanguage framework、純本機、無模型下載）；新增共用 `ChineseWordSegmenter`（詞＋原字串 range）供搜尋、剪貼簿與日後輸入校訂使用。（#85）

### 實驗（分支 feat/word-quickinput）

- 新增可關閉的詞快拼 PoC：`WordQuickTable`、`InputEngine.setWordQuickMode`；**混合模式**保留一般 CIN 單字（1–3 碼前綴、snippet、fuzzy、autoCommit、VRSF 不再攔一般前綴），3 碼合併一般 CIN 字與 3 字詞候選、4 碼合併一般 CIN 精確候選（優先）與 2／4 字詞候選（去重；無精確 CIN 字時詞優先於 fuzzy）；同碼詞沿用 VRSF（Space 第1、v/r/s/f 第2–5）並可用候選窗選第6以後
- **2／3／4 字詞合併同一張表**：4 字 HHHH（4 碼）、3 字 HHH（3 碼）、2 字 HTHT（4 碼，每字首碼＋尾碼）；`WordQuickTable` 支援混合 `codeLengths [3,4]`、loader 上限 1,000,000 行；`InputEngine` 依 3／4 碼接受詞候選
- 新增 `tools/build_word_quick.py`（讀使用者自備 `liu.cin`＋開放詞頻，裝置端建表，不提交字表）與 `tools/build_wiki_word_freq.py`（`--lengths 2,3,4`）；各字長內新聞／Wiki 50:50 正規化排序
- 預設 Wiki 詞頻 ≥100（精簡）＋ **4字 HHHH、3字 HHH、2字 HTHT**；合併表 559,152 詞、199,808 碼、14.4MB：2字 230,017（top-1 96.11%、max 47）、3字 248,363（HHH 撞碼重：平均 14.24、max 227、top-1 65.86%、top-5 91.52%）、4字 80,772（top-1 96.80%、max 100）；全表 top-1 85.75%、top-5 97.20%
- 術語：以 3／4 碼用於詞輸入稱「詞快拼」；以嘸蝦米字表為基礎稱「蝦米詞快拼」，以倉頡字表為基礎稱「倉頡詞快拼」（尚未實作）
- 設定程式 →「輸入」新增「蝦米詞快拼（實驗）」：預設關閉、4字排列預設 HHHH、3字排列預設 HHH、2字固定 HTHT、可生成／匯入／原子替換 `word_quick.tsv`（0600）；引擎依偏好與 `size|mtime` 簽章安全重載，未匯入或缺表回落一般 CIN；詞快拼開啟但候選窗為固定／橫排時顯示「游標跟隨＋直排」建議與一鍵切換（不強制，保留 fallback）
- 本機 Swift 生成器 `WordQuickGenerator`＋設定頁「生成詞碼表…」sheet：讀本機 `liu.cin`＋自選來源資料夾（自動下載路徑或 repo）自動偵測語料，依所選排列生成；**不上傳、不內建、不打包衍生詞碼表**，輸出只留本機 0600；與 Python 參考表位元組一致。倉頡詞快拼可直接採用／匯入生成結果（不需裝置端生成，待多字表平台）
- 啟動前可選語料（萌典／維基／新聞）與 Wiki 詞頻門檻 50／100／200（三級）；「專業詞庫」頁新增詞快拼 adv 開關，生成時納入已啟用專業詞庫詞彙並優先（+0.5 boost）
- 新增偏好鍵 `wordQuickEnabled`（false）、`wordQuickPattern`（HHHH）、`wordQuickPattern3`（HHH）、`wordQuickUseMoedict/Wiki/News`（true）、`wordQuickWikiThreshold`（100，allowed 50/100/200）、`wordQuickAdvEnabled`（false）；schema 90→98 鍵；詞碼表不內建不提交
- 修正右下浮動模式指示器：放大字體級距時整體（背景、留白、全形 badge 空間）等比放大，不再固定 68×32；新增 policy 測試
- 16 種排列量測與碰撞／限制寫入 `docs/audits/20270101-word-quickinput-poc.md`，設定 UI 只提供排列自填；`docs/usage.md`、App 說明同步

## [0.6.1-beta] - 2027-01-02

### 新增

- 常駐模式指示器整合全型／半形狀態（#74）：`Shift+Space` 切換全型時選單列與右下狀態窗旁顯示「全」，半形不顯示；tooltip／Accessibility label 同步標示全型／半形；右下膠囊寬度自動調整，預設關閉與點擊切換中英行為不變。

### 驗證

- 新增 deterministic property／fuzz 測試（`YabomishIM/Tests/test_properties.swift`）：`FullWidthInput` 全 ASCII 映射與非目標字元不變（順帶修正非 ASCII 數字被誤轉全型的問題，現在只轉 ASCII `0`–`9`）、`ClipboardDeliveryPolicy` 完整決策條件、`authorizedKeyAccount` URL 綁定、語料 zip 白名單，以及 CIN 文字與畸形 CINM 二進位 fuzz。
- 新增 Lean 4 抽象規格與證明（`verification/lean/YabomishSpec.lean`、`tools/verify-lean.sh`）：驗證全型數字／字母範圍與不變性、剪貼簿自動貼上條件、Keychain 帳號與 URL 綁定。Lean 只覆蓋純邏輯模型，不取代 Swift／OS／GUI 測試。

### 修正

- **Shift+Space 全型模式（還原傳統嘸蝦米行為）**：`Shift+Space` 改為切換半形／全型模式，不再只直接送入單一全型空白；全型模式下閒置數字鍵輸出全型阿拉伯數字（０–９）、`Space` 輸出全型空白（U+3000），英文模式字母輸出全型英文字母（ａ–ｚ／Ａ–Ｚ，Shift 為大寫）。中文組字／選字、注音與拼音模式、`Shift+8` 萬用碼不受影響；`,,` + `Space` 維持直接輸出全型空白。全型模式在輸入法執行期間共用，重新啟動輸入法後回到半形。

### 安全性

- 語料下載解壓改為白名單：只接受 `*.bin`、`terms_*.bin`、`emoji_char_map.json`、`region_*.txt`，拒絕 `commands.json`、`ai-endpoints.json`、snippets、Plugins 等非語料檔，避免壓縮檔覆寫設定或注入指令。
- CIN 匯入與編譯統一限制 100 MB／500,000 行，超大或畸形字表直接拒絕，不讀入整檔；字表內容永遠只當資料解析，不執行。
- Application Support 目錄與 `freq.db`、`commands.json`、`ai-endpoints.json`、`user_snippets.json`、`liu.cin`、`debug.log` 等敏感檔收緊為 `0700`／`0600`。
- `yabomish-settings` skill 改為固定版本安裝並新增安全規則（不得自行 `--allow-risky`、不得修改 `commands.json`／AI／Plugins／skill 檔）；新增 skill 文件危險指令掃描測試。
- AI HTTP 的 Keychain 帳號改為綁定 Base URL：`endpoint/<名稱>` 僅在目標 URL 與該端點相同時使用，`default` 僅限全域 Base URL；拒絕任意帳號名稱，避免被改寫的 preset 把已存 API key 送往第三方 URL。
- `,,RL` 重載自訂指令後若含 shell 條目會提示數量與「輸入對應快捷碼才會執行」，不再靜默；補上語料 SHA-256 比對、`FreqTracker` 安全輸入抑制與 shell 計數回歸測試（`testSecurity*`）。
- 新增 `docs/security.md`：整理各風險面的自動化測試／實測探針、已知限制（同使用者設定篡改、shell 本質、Secure Input host 漏洞、debugMode、AI 端點信任、語料供應鏈）；稽核明細見 `docs/audits/20261231-ime-security-tests.md`。
- 文件補充隱私與安全邊界、debug log 敏感性與 input method 信任邊界；完成 CIN／skill／debug log／SQLite 隱私與簽章測試。

## [0.5.16] - 2026-12-30

### 新增

- **可選打字機按鍵音（#71）**：設定 → 介面新增「打字機音效」開關、0–100% 音量滑桿與試聽；預設關閉。按鍵落下即播放（每個按鍵一次，包含組字碼、選字鍵與 `,,` 指令字元；不是送字才播）；同一鍵固定音色：字母與數字依實體鍵碼固定對應敲擊音（不輪播、不隨機），標點符號有獨立短音，空白、退格、換行各自獨立（換行改用 Chosic Typewriter Desk 不同取樣）；不計數、不播行尾鈴。Cmd／Control／Option 組合鍵、修飾鍵、功能鍵、Esc／Tab／方向鍵、自動重複與安全輸入欄位不播放。改用預載 `AVAudioEngine` 8-voice 播放池，按鍵路徑只 schedule buffer（背景預載約 121 ms，之後每次呼叫平均約 0.06 ms），但播放仍佔用少量音訊 CPU／輸出延遲；高速打字者若覺節奏干擾建議關閉。
- **可選錯誤提示音（#72）**：設定 → 介面新增「錯誤提示音」開關、音量與試聽；預設關閉。只在需要提醒的失敗時播放：翻譯／OCR 的驗證或執行失敗、`,,V` 系列剪貼簿無文字／無圖片、`,,AI`／一鍵指令與 `commands.json` 自訂指令失敗；一般打字錯誤、未知命令與組字中按鍵不響。同一錯誤 0.9 秒內不重複；安全輸入與系統靜音下不出聲，HUD 文字仍保留。
- **AAC 音效素材**：13 個 `.m4a`（AAC-LC、44.1 kHz、單聲道、96 kbps，合計約 39 KB）隨 IM 與偏好設定 App 打包；素材全部源自 CC0 錄音（BigSoundBank、Freesound 801118、Chosic、OpenGameArt），出處、處理與 SHA-256 見 `docs/licenses/sounds.md`，App 內建 `Sounds/ATTRIBUTION.md` 與 SoundType MIT 授權，關於頁與 `NOTICE` 同步列出。

 ### 文件與工程

- **God class 第三輪重構**：`YabomishInputController.swift` 1,319 → 197 行，按鍵路由抽成 `InputKeyMap`／`InputKeyRouter`，engine delegate／候選窗事件抽成 `InputEngineEventHandler`，session／模式流程移入 `YabomishInputController+SessionMode.swift`；`CandidatePanel.swift` 1,142 → 376 行，拆出 `CandidatePanelStyle`、外觀、游標佈局、固定佈局與互動五個專責檔。對外行為與設定鍵不變；variant matrix、測試排除清單與文件架構樹同步更新。
- 設定鍵由 86 增至 **90 鍵**（新增 `typewriterSoundEnabled`／`typewriterSoundVolume`／`errorSoundEnabled`／`errorSoundVolume`）；`docs/settings-schema.json`、`docs/settings-reference.md`、`skills/yabomish-settings`、`docs/usage.md`、App 說明、README、網站手冊與 FAQ 同步更新；設定搜尋索引新增兩個音效項目。
- 管理程式「說明」頁新增無條件「AI 助手與本機 skill」引導與搜尋索引，說明如何以 `omp --skill=skills/yabomish-settings`（或其他 agent skills 目錄）載入、請 agent 用 `tools/yabomishctl.py` 開關功能，以及 CLI 與 GUI 共用 suite／廣播機制；`README.md`、`docs/usage.md`、`help.md`、網站手冊同步補上。音效相關說明全面更新為固定鍵音、標點獨立音、低延遲播放與高速打字者關閉建議、實際 keyDown 範圍、錯誤提示音實際觸發範圍與 CC0／SoundType MIT 出處。
- 建置與打包清單（`yabomish.sh`、`tools/release.sh`）同步加入 `Resources/Sounds` 與 `SoundEffectPolicy.swift`；`run_tests.sh`／`run_panel_e2e.sh` 連結 AVFoundation／Carbon。
- 新增 `SoundEffectPolicy` 單元測試（按鍵分類含標點、固定鍵音設定、A–Z 26 組唯一固定 profile、音量夾限、安全輸入／關閉／重複閘門、錯誤 debounce）與 AAC 素材解碼／音訊引擎預載測試；音效播放失敗（素材缺漏）靜默不影響輸入流程。

## [0.5.13-beta-1] - 2026-12-30

### 新增

- **摘要指令**：新增內建 `,,SUM`（預設繁體中文三行摘要）；`sumtw`／`sumus`／`sumjp` 三語摘要範本加入「匯入預設範本」，未匯入時也以內建 prompt 提供、匯入後可自訂。摘要家族沿用 `,,AI` 的 AI 來源與提示窗流程；內建摘要 `sum` 是唯一允許的 3 碼 preset 例外（只在 `,,` 命名空間觸發）。
- **oMLX 本機 AI 支援**：設定精靈新增 oMLX `:8000` 探測；本機端點若要求 API key（401/403）仍會列出並提示確認服務身分，設定步驟可填 API key、模型名稱必填（oMLX 省略 model 回 422）。切換到本機目標時清空舊 key，避免雲端金鑰送到 localhost；oMLX 不放入一鍵指令的 `local:N`，改用已存端點。手動設定、`docs/usage.md` 與網站手冊同步補上 Ollama／LM Studio／oMLX 埠與驗證說明。實測記錄見 `docs/audits/20261230-omlx-cai-selftest.md`。

## [0.5.10] - 2026-12-30

### 新增

- **系統翻譯 `,,TR`（Phase 1）**：以 macOS 26+ Translation.framework 本機翻譯剪貼簿文字，支援 12 種目標語言設定；`,,TR<lang>`（如 `,,TRen`／`,,TRus`／`,,TRtw`／`,,TRcn`／`,,TRja`）單次覆寫目標，不改設定。不自動下載語言包、不上傳；macOS 14/15 以 weak link 編譯，執行時提示系統版本不足。設定程式的目標語言與自定義指令集中在 **設定 → 翻譯** 分頁（含指令後綴速查）。
- **自定義翻譯指令**：設定 → 翻譯 → 「自定義翻譯指令」可新增 `,,TR<別名>` 對應目標語言，存於 `translationCustomCommands` JSON；別名限 1–16 個英文字母、最多 64 筆，同名覆蓋內建別名；目標可選常用語言或輸入自訂 BCP-47 代碼，存檔後 IM 自動重讀。
- **剪貼簿圖片 OCR（`,,VA` fallback）**：剪貼簿無文字但有圖片時，以 Apple Vision `VNRecognizeTextRequest` 辨識（zh-Hant／zh-Hans／en-US），再套用既有簡繁／台灣用語轉換與貼上流程；文字與圖片同時存在時文字優先。
- **翻譯圖片 OCR fallback（`,,TR`）**：`,,TR` 與 `,,TR<目標>` 遇到只有圖片的剪貼簿時，先以 Apple Vision OCR 辨識再進入既有系統翻譯流程（來源語言偵測、1500 字上限、分段進度與安全交付）；文字與圖片同時存在時仍以文字優先；OCR 期間顯示「圖片文字辨識中…（完成後翻譯）」，辨識失敗、無文字或剪貼簿中途變更時保留剪貼簿並顯示狀態提示。
- **一般聯想自動收起（#67）**：非 AFM 的一般聯想（含英文 next-word）候選窗套用「聯想候選窗停留秒數」（`suggestDisplayTimeout`）：預設 6 秒後自動收起，設 0＝不清除。逾時只在焦點仍在同一輸入法 session、組字已空且面板可見時收起，不影響組字／特殊模式候選。
- **聯想與 AFM 顯示秒數拆分**：設定 → 聯想分為「聯想輸入」與「AFM 停頓補全」兩個獨立區塊；`afmSuggest` 不再依賴 `suggestEnabled`，可只開 AFM 不開聯想，或只開聯想不開 AFM。AFM 使用既有 `afmDisplayTimeout`（標籤改為「AFM 建議顯示秒數」）；一般聯想使用新 `suggestDisplayTimeout`。升級時若未設定新 key，fallback 沿用既有 `afmDisplayTimeout` 值。schema／settings reference 同步至 86 鍵。

### 修正

- **移除 AFM 保守校對 POC**：實測 AFM 無法可靠區分繁簡或進行錯字／專有名詞校訂（issue #68），移除 `,,FIX` 指令、相關設定 UI、文件與測試；AFM 維持停頓補全用途，不提供自動校對。詳見 `docs/audits/20261230-afm-autocorrect-feasibility.md`。
- **翻譯／OCR 長文進度與安全交付**：`,,TR` 與 `,,VA` 進度改為持續狀態 HUD（完成／錯誤訊息停留 3 秒），不再沿用 0.6 秒模式提示；長文（>400 字）以每段 400 字分段翻譯並回報段數進度。來源／辨識結果 ≤200 字且 1 秒內完成、焦點／游標（選取範圍）／剪貼簿未變且不在組字中才自動貼上；超過 200 字、耗時超過 1 秒或任一狀態變更時改放剪貼簿並提示按 `Cmd+V` 貼上（或 `,,V`）；中途剪貼簿已變更則保留新內容、不覆寫也不貼上。翻譯與 OCR 共用 request token，避免舊動作的結果或進度覆蓋新動作 HUD。詳見 `docs/audits/20261230-translation-long-text-delivery.md`。
- **翻譯設定頁使用說明與貼上引導**：翻譯／OCR 完成放入剪貼簿時，HUD、App 說明與文件統一建議按 `Cmd+V` 貼上（或 `,,V`）；設定 → 翻譯新增「使用說明」區塊，列出翻譯步驟、單次指定語言、200 字／1 秒自動貼上條件、剪貼簿變更保護與圖片 OCR 操作。

### 文件與工程

- **God class 重構**：`YabomishInputController` 抽出 `HUDToastPresenter`、`ClipboardTranslationCoordinator`／`ClipboardOCRCoordinator`、`EnglishSuggestionCoordinator`（controller family 2,655 → 2,043 行）；`InputEngine` 抽出 `CommaCommandDispatcher` 與 `ReverseLookupModes`（1,233 → 804 行）；`FreqTracker` 拆成 `FreqStore`（SQLite）／`FreqSync`（JSON 遷移與同步）／`FreqTracker` facade（668 → 377 行）。詳見 `docs/audits/20261230-god-class-refactor.md`。
- **God class 第二輪拆分**：controller 的 AFM／LLM 抽成 `AFMCompletionCoordinator`（293 行）／`LLMCommandCoordinator`（334 行），舊 extensions 縮成 36／32 行 adapter；`Prefs.swift` 1,195 → 258 行＋8 個領域檔；`PrefsStore.swift` 568 → 98 行＋6 個領域檔。管理程式 review 修正 MINIMAL 說明／控制項、搜尋索引與多詞查詢、ContextProfile suite 隔離、語境複製、快捷碼註解保留、釘選碼鎖定、AI 目錄建立、詞庫 variant 路徑與無障礙標籤等。詳見 `docs/audits/20261230-afm-llm-prefs-split-and-prefs-review.md`。
- **一般聯想逾時測試**：隔離 controller harness 驗證一般聯想 0.3 秒後清除候選並隱藏面板、0 秒不清除（6/6）；`suggestDisplayTimeout` metadata 依賴 `suggestEnabled`（AFM 的 `afmDisplayTimeout` 依賴 `afmSuggest`），schema／settings reference 同步。
- 設定鍵由 84 增至 **86 鍵**（新增 `translationCustomCommands` 與 `suggestDisplayTimeout`），同步 `docs/settings-schema.json`、`docs/settings-reference.md`、variant matrix 與 `skills/yabomish-settings`；README／`docs/usage.md`／App 說明／網站手冊補上 `,,TR` 語言後綴、自定義指令與 OCR 說明。
- **翻譯設定頁**：設定程式新增獨立「翻譯」分頁（tag 13），集中系統翻譯目標語言、自定義翻譯指令、指令後綴速查與使用說明；輸入頁移除原重複區塊。設定程式、App 說明、README、`docs/usage.md`、網站手冊、variant matrix 與 `yabomish-settings` skill 的頁面路徑統一為 設定 → 翻譯；`docs/settings-schema.json`／`docs/settings-reference.md` 補上 UI 位置。14 頁 GUI（nano 10 頁）。
- **文件、FAQ 與截圖全面更新**：README、`docs/usage.md`、網站手冊、App 說明與 FAQ 補上 `,,TR` 圖片 OCR fallback、`,,VA` 用途差異、聯想／AFM 分開秒數與可獨立開關說明；重拍設定程式全部 14 頁截圖（新增切換、英數、聯想、一般詞庫、模式提示、介面、說明），同步更新 `docs/images/`、`images/` 與 `site/public/images/`；網站頁尾版本更新為 v0.5.10。
- **翻譯／OCR 長文交付測試**：新增 `ClipboardDeliveryPolicy` 決策測試（短句快速自動貼上、剪貼簿變更優先、焦點／組字／選取／長文／慢速）與 `TranslationSupport.splitIntoChunks` 測試（段落、emoji grapheme、1500 字上限）；實測 Translation.framework 790 字分 2 段、progress 1/2→2/2、耗時 10.28 秒。詳見 `docs/audits/20261230-translation-long-text-delivery.md`。
- 驗證：`./yabomish.sh test` **885 passed, 0 failed**（含 CLI 22 tests、skill workflow 6 tests）；`gen_prefs_table.py --check`（86 鍵）、`check-variant-matrix.rb`（38 rows）、full／nano build、panel e2e（35 passed）、`cd site && npm run build`（13 pages）與 `git diff --check` 全部通過；`docs/audits/20261230-tr-image-ocr-fallback.md` 另記錄實際 Vision + Translation harness。

## [0.5.9-beta] - 2026-12-29

:::note Beta 說明
本版彙整上次公開 pre-release（`0.5.5-beta.3`）之後的所有更新，包含常駐模式指示器、中英切換緩衝交接、AFM 快速開關與時間滑桿、剪貼簿智慧貼上／台灣用語轉換，以及本機 agent 設定介面。DMG 以 Developer ID 簽章、Apple 公證並 staple 後以 pre-release 發佈。
:::

### 新增

- **可選常駐中英模式指示器（#50／#51）**：設定 → 模式提示 → 常駐模式指示器提供「選單列指示器」與「右下狀態窗」兩個獨立開關，可單開、可同時開啟（`modeIndicatorStyle`：`off`／`menubar`／`floating`／`both`，預設 `off`）。兩者統一以品牌炸蝦標顯示模式——**彩色＝中文、單色 template＝英文**，不再使用「中／英／蝦 中／蝦 英」文字。選單列項目點擊切換；右下狀態窗可拖曳並記憶位置、閒置 4 秒變淡、滑過或打字恢復、點擊切換、右鍵可重設位置或關閉，另可調圖示大小（10–24 pt）與背景透明度（30–100%）。只在 Yabomish 是目前 Input Source 時顯示，切到 ABC／其他輸入法自動隱藏；不修改系統 menu bar 的 Input Source 圖示，也不受「顯示模式提示」開關影響
- **中英模式切換緩衝交接**：切換中英時不再一律丟棄未送出的組字。中文一般 CIN 字根（純 ASCII 字母、非特殊模式）切英文時直接轉為英文字面送出；英文聯想的 marked `engPrefix` 切中文時回填為小寫 CIN 組字並顯示候選窗（不超過字表最大碼長），超長或不合格則保留英文字面；`,,` 指令、`PIN:`、萬用碼 `*`、注音／拼音／同音字維持照舊清除。Shift／Caps Lock 與輸入法選單切換共用同一交接邏輯
- **剪貼簿智慧貼上（`,,VA`）與台灣用語詞彙轉換（issue #58）**：`,,VA` 以本機 NaturalLanguage 判斷剪貼簿文字語言，只有簡體中文且高信心時轉繁體（經 OpenCC `TWPhrases`／`TWVariants` 套用台灣用語：`軟件`→`軟體`、`鼠標`→`滑鼠`、`網絡`→`網路`、`內存`→`記憶體`、`出租車`→`計程車`），其他語言／混排／低信心一律原樣貼上；`,,VS` 還原台灣→大陸用語後轉簡體，`,,VT` 維持純字形轉換。貼上沿用 `,,V` 的剪貼簿還原流程；詞表 vendored 於 `YabomishIM/Resources/tw_terms.json`（Apache-2.0，含 `docs/licenses/OpenCC-Apache-2.0.txt`），含最長匹配與 `的士` 誤切防護
- **AFM 補句快速開關（`,,FM`）**：`,,FM` + Space 切換 AFM 停頓補全開／關，toast 顯示 `AFM 補句 ON`／`OFF`；寫入共用 defaults 並廣播 `com.yabomish.prefsChanged` 即時同步設定視窗；開啟時若有語境立即重新排程，關閉後在途結果不再顯示
- **AFM 時間設定改為滑桿並保留數字預設**：AFM 停頓秒數改為 0.5–10 秒滑桿（步進 0.1 秒），建議顯示秒數改為 0.5–10 秒滑桿、0＝不清除（步進 0.5 秒）；兩者都保留原本的數字預設按鈕（停頓 0.6／1.2／2.0；顯示 不清除／3／6／10），滑桿與預設並存
- **本機 agent 設定介面（#52）**：`tools/gen_prefs_table.py` 同步產生 `docs/settings-schema.json`（83 鍵：型別、預設、allowed／min-max／pattern／depends_on、variants、sensitive／risky、動態鍵、6 組 profiles）與 `docs/settings-reference.md`；新增 `tools/yabomishctl.py`（`schema`／`get`／`validate`／`set`／`apply`／`profile`／`backup`／`restore`，支援 `--dry-run`／`--json`／`--suite stable|dev|nano`）。寫入前全鍵驗證、失敗 rollback、成功自動廣播 `com.yabomish.prefsChanged`；`aiAPIKey` 唯讀（Keychain／GUI 管理）；風險鍵需 `--allow-risky`；同步更新 `skills/yabomish-settings/SKILL.md`

### 改進

- **「模式提示」頁重新整理**：側邊欄順序移到「切換」之後（tag 仍為 8，`-page 8` 不變）；中央 HUD 的開關、字級、透明度收在同一區段；常駐模式指示器只留位置／圖示大小／背景透明度，移除重複的候選窗字型／字色／描邊控制與誤導的「需開啟候選字描邊」提示
- **常駐指示器改用品牌炸蝦標**：選單列獨立 `NSStatusItem` 與右下狀態窗不再顯示文字，改以彩色炸蝦標（中文）／單色 template 炸蝦標（英文）顯示目前模式；右下狀態窗改以 `NSImageView` 顯示圖示，tooltip 與無障礙標籤使用「中文／英文」，右鍵選單改為「切換中文／英文」
- **文件與說明對齊**：更正 menu bar 圖示代表系統 Input Source 的說明（不隨 Yabomish 內部 Shift／Caps 中英模式切換），補上中央 HUD 與系統 ABC 英數輸入的替代方案；同步更新 README、`docs/usage.md`、App 說明、網站手冊、variant matrix、settings reference／schema 與 `skills/yabomish-settings`

### 修正

- **`,,V`／`,,VT`／`,,VS`／`,,VA` 貼上無反應**：合成 Cmd+V 需要 PostEvent（輔助使用）權限，換成 Developer ID 簽章後舊 cdhash 的 TCC 授權失效，`CGEvent.post` 被靜默丟棄；`engineDidPasteText` 先以 `CGPreflightPostEventAccess()` 檢查，未授權時改用 IMK `client.insertText` 並一次性呼叫 `CGRequestPostEventAccess()` 請求權限；有權限時仍走剪貼簿＋Cmd+V
- **nano 管理程式空白圖示**：`YabomishNanoPrefs.app` wrapper 的 `Info.plist` 補上 `CFBundleIconFile=icon_nano`，Resources 帶入 `icon_nano.icns`；release 與原始碼安裝路徑同步修正
- **候選窗顯示測試偏好殘留**：E15 候選窗渲染 e2e 改以 `defer` 還原字色、字型、描邊、位置、透明度與特效，避免測試中斷時把 `#FF8800`／`serif`／`fixed` 留在 stable suite
- **AFM 續寫語言判定 POC（#56，僅保留評估）**：新增 `AFMLanguage.targetEnglishPOC` 與 105 筆 table-driven 測試作為基準；36 筆語境實測與現行 heuristic 36/36 一致，不接 runtime（結論 wontfix）

### 工程

- 新增 `YabomishIM/Resources/mode_indicator_shrimp.png`（128px 彩色炸蝦標，可由 `tools/make_icons.swift` 重建），`yabomish.sh` 與 `tools/release.sh` 核心資源清單同步納入
- 新增 `StatusIndicatorPolicy`／`ModeSwitchHandoff`／AFM 語言 POC 等 headless 測試，以及 controller／候選窗 e2e；schema 漂移檢查納入 `./yabomish.sh test`
- 更新 `docs/settings-reference.md`、`docs/settings-schema.json`、`docs/usage.md`、`site/src/content/chapters/*`、`skills/yabomish-settings/SKILL.md` 與 `tools/variant-matrix.yaml`
- 驗證：`./yabomish.sh test` **751 passed, 0 failed**；`tools/test_yabomishctl.py` **22 tests OK**；`tools/test_skill_workflow.py` **6 tests OK**；`gen_prefs_table.py --check`（83 鍵）、`check-variant-matrix.rb`（36 rows）、`cd site && npm run build`（13 pages）、`bash -n tools/release.sh yabomish.sh`、`git diff --check` 全數通過

## [0.5.7-beta.3] - 2026-12-29

### 變更

- **常駐模式指示器改用品牌炸蝦標**：選單列獨立 `NSStatusItem` 與右下狀態窗不再顯示「中／英」「蝦 中／蝦 英」文字，統一以炸蝦標顯示目前模式——彩色＝中文、單色 template＝英文；右下狀態窗改以 `NSImageView` 顯示彩色／單色炸蝦標，點擊切換與右鍵選單維持不變。右下外觀只保留圖示大小（10–24 pt，`modeIndicatorFontSize`）與背景透明度（`modeIndicatorBgOpacity`）；文字用的字型／字色／描邊不再套用到右下狀態窗（原本以一般 `NSTextField` 套負 `strokeWidth` 會呈現內側描邊；候選窗與中央 HUD 仍走 `OutlinedLabel` 外側描邊）
- **「模式提示」頁不再與候選窗混在一起**：側邊欄順序移到「切換」之後（tag 仍為 8，`-page 8` 不變）；中央 HUD 的開關、字級、透明度收在同一區段；常駐模式指示器只留位置／圖示大小／背景透明度，移除重複的候選窗字型／字色／描邊控制與誤導的「需開啟候選字描邊」提示
- **AFM 時間設定改為滑桿並保留數字預設**：AFM 停頓秒數改為 0.5–10 秒滑桿（步進 0.1 秒，保留 0.6／1.2／2.0 預設按鈕）；建議顯示秒數改為 0.5–10 秒滑桿、0＝不清除（保留 不清除／3／6／10 預設按鈕）；`Prefs`、設定程式、schema 與文件同步放寬／調整範圍（停頓 0.5–10 秒、顯示 0–10 秒）

### 修正

- 右下狀態窗與選單列指示器不再使用「中」「蝦」等字樣；選單列 tooltip 與無障礙標籤改用「中文／英文」，右鍵選單改為「切換中文／英文」
- 設定搜尋索引同步移除指示器的文字外觀關鍵字，改列炸蝦圖示／圖示大小／背景透明度

### 工程

- 新增 `YabomishIM/Resources/mode_indicator_shrimp.png`（128px 彩色炸蝦標，`tools/make_icons.swift` 可重建），`yabomish.sh` 與 `tools/release.sh` 核心資源清單同步納入
- `StatusIndicatorPolicy` 測試改驗彩色／單色 template 選擇與無障礙標籤；更新 README、`docs/usage.md`、App 說明、網站第 2／4／8／10 章、variant matrix 與自動生成 settings reference／schema

## [0.5.7-beta.2] - 2026-12-29

### 新增

- **台灣用語詞彙轉換（`,,VA`／`,,VS`，issue #58）**：`,,VA` 簡→繁在 ICU `Hans-Hant` 後套用 vendored OpenCC `TWPhrases`／`TWVariants` 詞表（`軟件`→`軟體`、`鼠標`→`滑鼠`、`網絡`→`網路`、`內存`→`記憶體`、`出租車`→`計程車`），最長匹配；`的士` 只在句尾／標點／ASCII 或常見計程車搭配字（司機／站／費…）時轉換，避免 `的士兵`／`他的士氣`／`他的士官`／`著名的士林夜市` 被誤切；輸出 `計程車兵` 還原為 `的士兵`（`計程車兵分兩路`／`兵力` 等合法序列不修復）。`,,VS` 先修復 `計程車兵`→`的士兵`，再以 `TWPhrasesRev` 還原台灣→大陸用語（`軟體`→`软件`、`計程車`→`出租车`）後 ICU 簡化；`,,VT` 維持純字形不變。詞表 `YabomishIM/Resources/tw_terms.json`（44 KB，`tools/build_tw_terms.py` 由 pinned OpenCC commit `85cd9bb7` + SHA-256 驗證產生，ICU canonical key 對齊；零第三方 runtime 依賴，Apache-2.0 全文 `docs/licenses/OpenCC-Apache-2.0.txt`）
- **本機 agent 設定 schema／CLI 與情境模版（issue #52）**：`tools/gen_prefs_table.py` 同步產生 `docs/settings-schema.json`（83 鍵：型別、預設、allowed／min-max／pattern／depends_on、variants、sensitive／risky、動態鍵清單、6 組 profiles）與含約束欄的 `docs/settings-reference.md`；新增 `tools/yabomishctl.py`（schema／get／validate／set／apply／profile／backup／restore，`--dry-run`、`--json`、`--suite stable|dev|nano`）。寫入前全鍵驗證（含 suite variants）、整 domain `defaults import` + 精確刪鍵、失敗 rollback、成功自動廣播 `com.yabomish.prefsChanged`（JXA `$(), $()` 實測送達）；`aiAPIKey` 唯讀（Keychain/GUI 管理；get 遮蔽、backup 不匯出、不進模版），風險鍵需 `--allow-risky`；backup/restore 含動態鍵（`domain_*`、`appModeMemory`、`globalEnglishMode`、`downloadedCorpusVariant`）、備份 suite/domain 不符需 `--force-suite`、備份檔原子替換並強制 0600；`set suggestStrategy` 同步清除失效的 `suggestLayerOrder`；6 組 profile（writing、speed-typing、local-ai、low-distraction、english-bilingual、debug）。`skills/yabomish-settings/SKILL.md` 改以 CLI 為操作路徑並補載入／備份注意事項；測試 `tools/test_yabomishctl.py`（22 項）＋`tools/test_skill_workflow.py`（6 項），已接入 `./yabomish.sh test`
- **#56 AFM 續寫語言判定 POC（評估結論：wontfix）**：新增 `AFMLanguage.targetEnglishPOC` 純函式與 105 筆 table-driven 測試（不改 runtime heuristic）；36 筆實測語境 POC 與現行 heuristic 36/36 一致（0 改善、0 惡化），混排／短英文／晶晶體 NL 誤判明顯，僅保留 POC 與報告 `docs/audits/20261229-afm-language-poc.md` 作為基準
- **文件與驗證對齊**：README／`docs/usage.md`／App 說明／site 第 4、7、8、10 章補 CLI、schema、83 鍵與廣播注意事項；`.gitignore` 允許追蹤 `docs/settings-schema.json` 與 `docs/licenses/`；schema 漂移測試（`--check`、allowed／bounds 對原始碼）納入 `./yabomish.sh test`

## [0.5.7-beta.1] - 2026-12-29

### 修正

- **`,,V`／`,,VT`／`,,VS`／`,,VA` 貼上無反應（DMG 重裝後 TCC 權限失效）**：合成 Cmd+V 需要 PostEvent（輔助使用）權限；舊權限綁在舊版 ad-hoc 簽章的 cdhash（`74632216…`）上，換成 Developer ID 簽章的 beta.4／beta.5 後 `CGEvent.post` 被 TCC 靜默丟棄，指令跑完卻沒有文字。`engineDidPasteText` 現在先以 `CGPreflightPostEventAccess()` 檢查，未授權時直接改用 IMK `client.insertText`（沿用 commit 的 marked range 處理與 `\n` 還原）並一次性呼叫 `CGRequestPostEventAccess()` 請求權限；有權限時照舊走剪貼簿＋Cmd+V（保留換行品質）。同時已 `tccutil reset` 清除本機綁舊 cdhash 的 PostEvent／Accessibility 殘留

### 新增

- **剪貼簿智慧貼上（`,,VA`，issue #55）**：新增內建指令 `,,VA` + Space，以 NaturalLanguage `NLLanguageRecognizer` 在本機判斷剪貼簿文字語言；只有簡體中文且信心 ≥ 0.7、領先第二名 ≥ 0.2 時轉繁體（`StringTransform("Hans-Hant")`），繁體／英語／日語／混排（晶晶體）／低信心一律原樣貼上，不猜。toast 顯示「簡體 → 繁體」或「未轉換」；貼上沿用 `,,V` 的剪貼簿還原流程（0.55 秒後還原）。`va` 列入保留碼（`CommaCommandRunner` 與 `AIConfigValidation` 副本），`,,V/VT/VS` 行為不變；`CommaCommandHelp`、README、`docs/usage.md`、手冊第 4 章、設定程式說明同步

## [0.5.5-beta.4] - 2026-12-29

### 新增

- **可選常駐中英模式指示器（#50／#51）**：設定 → 模式提示新增「常駐模式指示器」兩個獨立開關（可單選或同時開啟，`modeIndicatorStyle`：`off` 預設／`menubar`／`floating`／`both`）。`menubar` 在系統 menu bar 圖示旁另建獨立 `NSStatusItem` 顯示 `中`／`英`，點擊切換；`floating` 顯示右下可拖曳、位置記憶、閒置 4 秒變淡、滑過或打字恢復、點擊切換、右鍵重設／關閉的「蝦 中」／「蝦 英」非激活浮動藥丸。右下狀態窗外觀可調字級（10–24 pt，`modeIndicatorFontSize`）與背景透明度（30–100%，`modeIndicatorBgOpacity`；只套底色、文字保持不透明），字型／字色／描邊沿用 `toastFontStyle`／`toastTextColor`／`toastStroke` 等設定與候選窗共用。只是 Yabomish 內部模式，只在 Yabomish 是目前 Input Source 時顯示，切到 ABC／其他輸入法自動隱藏；不修改系統原本代表 Input Source 的炸蝦圖示，也不受中央 HUD `showActivateToast` 影響。設定程式與 IM 共用 `prefsChanged` 即時同步；新增 `StatusIndicatorPolicy` 純邏輯、`ModeIndicatorUI` 與 headless 回歸鎖；修正浮動藥丸文字在 attributedString 下未置中的問題
- **中英模式切換緩衝交接**：切換中英時不再一律丟棄未送出的組字。中文一般 CIN 字根（純 ASCII 字母、非特殊模式）切英文時直接轉為英文字面送出；英文聯想的 marked `engPrefix` 切中文時回填為 CIN 組字（小寫、不超過字表最大碼長），讓候選窗直接接續，超長或不合格則保留為英文字面。`,,` 指令、`PIN:`、萬用碼 `*`、注音／拼音／同音字維持照舊清除，不把指令字串送進文件。Shift／Caps Lock 與輸入選單 steady `setValue` 共用 `transitionEnglishMode`；新增純邏輯 `ModeSwitchHandoff`、`InputEngine.adoptComposingCode` 與 controller e2e E18
- **AFM 補句快速開關（`,,FM`）**：新增內建命令 `,,FM` + Space 切換 `afmSuggest`（AFM 停頓補全）開／關，toast 顯示「AFM 補句 ON／OFF」；寫入共用 defaults 並廣播 `com.yabomish.prefsChanged` 同步設定視窗；開啟時若有語境立即重新排程，關閉後在途結果不再顯示。非 MINIMAL 將 `fm` 列為保留碼，`,,H` 與文件同步
- **工程**：headless 回歸與 controller e2e 新增緩衝交接測試；詳見 `docs/audits/20261229-mode-switch-buffer-handoff.md`

### 修正
 
 - **nano 管理程式圖示**：`YabomishNanoPrefs.app` wrapper 的 `Info.plist` 漏寫 `CFBundleIconFile`，Finder／Dock 只顯示空白通用 App 圖示；現在 release 與原始碼安裝路徑都帶入 `icon_nano.icns` 並設定 `CFBundleIconFile=icon_nano`，與 nano 描線版識別一致
+- **候選窗顯示測試偏好殘留**：E15 候選窗渲染 e2e 改以 `defer` 還原字色、字型、描邊、位置、透明度與特效；先前測試中斷時會把 `#FF8800`／`serif`／`fixed` 留在 stable suite，造成字體看起來變橘色。已清除本機殘留並回到自適應預設

### 文件修正

- 更正 issue #50 指出的圖示說明錯誤：menu bar 圖示代表系統輸入方式（Input Source），不隨 Yabomish 內部 Shift／Caps Lock 中英模式切換。移除 README／手冊／網站／App 內說明中「右上角圖示隨中英模式切換」敘述，補上中央 HUD（中文「Yabo」／英文「A」）與系統 ABC 英數輸入的替代方案，並新增常見問題；同步更正 0.4.0 歷史條目

### 工程

- `StatusIndicatorPolicy` 加入 headless 測試；`ModeIndicatorUI` 排除於 headless 測試（UI-only），另由完整編譯與實機 UI 冒煙驗證
- 更新 README、docs/usage、App 內說明 FAQ、網站第 2／4／8／10 章、設定參考（79 鍵）、`skills/yabomish-settings` 與 variant matrix

## [0.5.5-beta.3] - 2026-12-28

:::note Beta 說明
回應 issue #49（中文組字字碼顯示風格）並補上英文 Caps Lock 大小寫 HUD；同時把設定程式的「顯示模式提示」收斂為所有模式 HUD 的統一閘門。beta.3 候選 DMG 已在本機安裝並經使用者驗收；正式 DMG 以 Developer ID 簽章、Apple 公證並 staple 後以 pre-release 發佈。
:::

### 新增

- **中文組字字碼大小寫選項（issue #49）**：設定 → 候選窗 → 組字顯示新增「字碼大小寫」小寫 abc（預設）／大寫 ABC 與即時預覽（`abc ／ [abc]` ↔ `ABC ／ [ABC]`）。僅改變中文組字顯示：游標模式底線 marked text 與固定窗 `[abc]` 前綴同步套用；`engine.composing` 維持原樣查表，`,,` 指令、`PIN:`、注音與同音字括號不改，英文組字／英文聯想 `engPrefix` 保留實際大小寫
- **英文模式 Caps Lock 大小寫 HUD**：英文模式且 Caps Lock 真正控制大寫（`englishToggleKey` 為 `shift` 或 `none`）時，Caps Lock 狀態變化在中央顯示 `ABC`（開）／`abc`（關）；Shift 暫時大寫與 Caps Lock 設為中英切換鍵（`capslock`／`both`）時不顯示。`EnglishCaseHint` 純判定＋狀態去重；Caps 快取於 activation／`setValue`／英文 toggle／`forceOff()`／安全輸入期間校準
- **模式提示開關統一（設定程式邏輯）**：`showActivateToast`（設定程式「模式提示 → 顯示模式提示」）現在統一控制：中英切換、`InputEngine` 特殊模式進出（速打／慢打／注音查碼／拼音查碼／同音字 `,,TO` 等）、英文 Caps Lock `ABC`／`abc`、從其他輸入法切入 Yabomish 的 HUD。新增 `InputEngineDelegate.engineDidShowModeHint` 分流模式提示與指令回饋；`engineDidShowToast`／`showCodeHintToast` 維持指令回饋、錯誤訊息、拆碼提示、密碼欄位提示、首次使用提示、語料下載狀態與 LLM 結果不受此開關影響
- **設定程式 UI 與同步邏輯**：候選窗頁新增「組字顯示」區段（segmented＋inline 預覽）；模式提示頁文案、設定搜尋索引同步；`composingCodeCase`／`showActivateToast` 寫入共用 UserDefaults suite 後由 `postChange()` 廣播 `com.yabomish.prefsChanged`，IM 重讀快照即時生效（`defaults write` 不發通知，仍需重啟 IM 或補發通知）

### 修正

- `,,TO` 進入同音字模式等特殊模式提示改走 `engineDidShowModeHint`，受模式提示總開關控制
- `englishToggleKey=capslock` 觸發 `forceOff()` 後重新校準 Caps 快取，改回 `shift`／`none` 時首次 `ABC` 不會被誤判重複；安全輸入提前 return 時仍更新快取
- `docs/settings-reference.md` 生成器對 `composingCodeCase` 正規化的預設值解析與候選窗設定頁縮排修正

### 工程

- Headless 回歸 `./yabomish.sh test` **472 passed, 0 failed**；Controller 功能 e2e（E16/E17）**23 passed, 0 failed**；CandidatePanel GUI e2e **35 passed, 0 failed**；min／full 編譯、網站 `npm run build`、`gen_prefs_table.py --check`（78 鍵）、`check-variant-matrix.rb`（34 rows）、`git diff --check` 全數通過
- 本機實際安裝 beta.3 DMG 並以安裝後輸入法打 `ab` 驗證：小寫組字顯示 `ab`、大寫顯示 `AB`；使用者驗收 OK。DMG 已於公證／staple 後發佈 pre-release；語料 zip 內容與 beta.2 相同，更新 `corpus_manifest.json` 至 `v0.5.5-beta.3`
- 更新 README、docs/usage、網站第 3／4／8 章、App 內說明 `help.md`、`skills/yabomish-settings`、`docs/settings-reference.md`（78 鍵）、variant matrix 與設定關聯文件；完整自審報告見 `docs/audits/20261228-composing-case-caps-hud.md`

## [0.5.5-beta.2] - 2026-12-28

:::note Beta 說明
beta.1 的安裝與介面修正版：修正 DMG 安裝器白版圖示與誤報取消、補回設定程式說明頁的關聯圖／FAQ／快速模版、以及英文模式 AFM 續寫誤出中文的問題。安裝器本體與設定程式說明頁已在 beta.2 重新建置、公證並 staple。
:::

### 修正

- **AFM 語言跟隨中英模式**：英文模式一律以英文 instructions／英文框架 prompt 產生建議（即使前文語境仍是中文），切換中英模式時清掉舊語言 ghost／快取並以目前語境重新排程；中文模式維持語境尾端判定（尾端 ASCII→英文）。英文目標回覆加 CJK 過濾，模型不聽指示時寧可不顯示也不讓英文模式跳出中文建議；新增 `AFMLanguage` 純函式回歸鎖
- **Stable DMG 說明頁補回共用文件與設定關聯圖**：`tools/release.sh` 建置 `YabomishPrefs.app` 時漏拷 `help.md`／`help-deps.png`（只有原始碼安裝會拷），DMG 版說明頁因此缺「關於 Yabomish」的設定關聯圖解、情境 FAQ 與快速模版對照；已與 `yabomish.sh` 同步複製。nano 說明頁只保留通用速查（full-only 聯想／詞庫關聯不顯示）；同步更新說明關聯圖與頁面文案（聯想頁名、抬升間隙條件、英文接續預測／候選窗位置、聯想語料三選、全域共用模式、重新執行啟動精靈），README／docs/usage／網站第 8 章一併對齊
- **DMG 安裝器補回炸蝦圖示**：stable 安裝器 app 先前未設 `CFBundleIconFile`、Resources 也沒有 icns，Finder/DMG 視窗只剩白版佔位圖示；改帶入彩色炸蝦 `icon.icns`（nano 維持描線版 `icon_nano.icns`）
- **DMG 安裝器不再誤報「已取消安裝」**：`root_install.sh` 殺 stable prefs 用 `pgrep -f "YabomishPrefs"`，連 `osascript` 的 `do shell script` 命令列（內含 `YabomishPrefs.app` 路徑）一起命中並送 SIGTERM；root_install 已完成複製，但 osascript 非零退出使安裝器走取消分支，跳過後續部署與開啟輸入方式。改用 `pgrep -x YabomishPrefs` 只比對 prefs 行程名（再以 `-prefsSuite` 過濾 dev/nano）；`yabomish.sh` 同步修正

### 工程

- headless 回歸 446 passed / 0 failed（含 `AFMLanguage` 中英模式判定、錯誤語言過濾、英文框架 prompt 測試）
- 同步更新 `YabomishIM/Resources/corpus_manifest.json` 至 `v0.5.5-beta.2`；語料 zip 內容與 beta.1 相同，重新產生 manifest 與 Release 下載網址

## [0.5.5-beta.1] - 2026-12-24

:::note Beta 說明
首個合併 beta：一次收錄 0.5.1 後全部未發佈內容（0.5.3/0.5.4 從未出貨）＋本輪英文三件套與中文詞級聯想。**尚未經人眼實測**（見「已知問題」）；正式版走 DMG＋公證。
:::

### 新增（本輪，2026-12-24）

- **英文 next-word 預測**：英文模式打完單字按空白，候選窗預測下一個字（`thank→you`、`i→don't`），數字鍵選字可鏈式連選；英數頁「英文接續預測」開關（預設開）。資料 Leipzig eng_web（CC BY 4.0）+ Tatoeba 口語句（CC BY 2.0）雙源合併，31,688 keys／1.3MB；縮寫式（don't/it's）保留、Tatoeba 吉祥物名 tom/mary 剔除以保品質
- **英文候選窗定位獨立**：英數頁「英文候選窗位置」三選——跟隨游標（預設）／固定位置／同中文設定。中文候選窗設定不受影響；AFM 續寫面板與英文聯想面板共用同一 resolver，不會跳位
- **英文常用詞表換 Tatoeba 衍生**：原 google-10000-english 無 LICENSE 檔（衍生自 Norvig count_1w → Google Trillion Word Corpus，標「Public Domain」無據）；改為 Tatoeba eng_sentences.tsv 頻率統計（CC BY 2.0），恰 10,000 詞、純 `[a-z]`、denylist tom/mary。授權標示全同步（AboutTab／README／yabomish_data／SOURCE.md），補 Leipzig CC BY 4.0 署名（© Universität Leipzig / Sächsische Akademie der Wissenschaften / InfAI，Goldhahn et al. LREC 2012）
- **中文詞級 ngram 管線打通**：預設聯想語料=wiki，但 `word_ngram.bin` 從未存在於 Resources——SOP zip 清單雖列名，手工 zip 對缺檔僅警告，預設語料路線對全體使用者長期靜默無效。補建置器清洗（wiki markup 值、長 key 剪枝、異體別名 臺→台／佈→布／綫→線 +356 key）與 `tools/build_corpus_zips.sh`（缺檔 fail-fast），檔案落 Resources 隨包出貨
- **說明頁語義分段渲染**：關聯圖=圖解＋折疊文字樹、情境 FAQ 卡片化（accent「?」圓標）、快速模版三卡並排；文字樹搜尋時自動展開
- **說明頁設定關聯圖解**：雙主題 PNG 注入說明頁（`tools/help-deps.html` 渲染）

### 新增（0.5.4／0.5.3，收錄未發佈段）

- **方案 C：lite/full SKU 合併**——單一 `Yabomish-<版號>.dmg`，語料等級改由首次精靈選擇（基本款／全量／暫不使用）；lite→full 升級路徑修復
- **啟動精靈升級首次設定**：第 3 頁真正寫入偏好（中英切換鍵四段選／聯想總開關／方向鍵瀏覽開關）；P3 加「聯想語料」三選與「AFM 停頓補全」開關（macOS 26+）；精靈美化＋快速模版三枚
- **AFM 建議顯示秒數**（不清除／3／6／10 秒，預設 6 秒）；**按鍵活動即消 AFM ghost**（任何按鍵先消 ghost）
- **方向鍵瀏覽聯想候選開關**（預設開＝維持現狀；關閉後純聯想態方向鍵穿給 app）；**AFM ghost 不再劫持數字鍵**（接受路徑僅餘滑鼠點）
- **輸入模式政策第四檔 global 全域共用**（#31）——前三檔 remember（預設）／resetChinese／resetEnglish 為 0.5.1 已出貨；本版新增「全機單一中英模式，最後切換者贏」，設定 → 切換 → 啟用時模式四選一

### 修正（本輪）

- **異體別名裂隙**：語料標準形→台灣慣用形單向別名（臺→台／佈→布／綫→線），「台灣」「電台」「宣布」不再查無
- **WBMM builder 值清洗**：wiki markup 污染（`&nbsp;`、`User:Shizhao`、`-- by`）全剔；`·` 中點名復活（`奧薩馬→本·拉登`）；tokenizer 邊界防護（`18th→th`、`café→caf` 膠合碎片）；長 key >4 剪枝（102,052→78,433）
- **英文 Escape/backspace 殘影**：預測面板在前綴空時按 Escape 收面板＋斷鏈＋吞鍵；退掉觸發空格預測即收
- **englishNextWord setter 寫 defaults**（跨進程 toggle 生效）；**共用候選面板路徑同吃 englishPanelMode resolver**（AFM 續寫面板不跳位）；右鍵選單 toggle 在英文 override 下寫 englishPanelMode
- **GUI E2E 補 fixedOverride 三案＋套件開頭重置掃描**（修跨執行 UserDefaults 殘留）；`run_panel_e2e.sh` 固化編譯執行

### 已知問題（beta 測試重點）

- **英文模式標籤閃動**：dev 版在 `inputModePolicy=global` + `globalEnglishMode=1` 下，系統 `.English` mode 為 TIS-disabled（`tsInputModeDefaultStateKey=false`），每次推送被系統退回 container 並被 global 政策拒收，形成自持循環（22 分鐘 104 次推送）。**預設 remember 政策不受影響**；root cause 已定位未修（修法：推送前守衛／plist default true／引導使用者啟用）
- 英文 next-word 鏈式手感、候選窗跟隨游標實際觀感、中文詞級聯想是否真出現——**皆未經人眼確認**，請 beta 重點測

### 工程

- 新增回歸：EnglishBigram（thank→you／going→to／i→don't）、EnglishPanelPosition 三檔、EnglishTrie 詞表（10,000 詞／頭部序／純 a-z／denylist）、中文詞級 live bin（中華→人民、台/臺同值）——headless 434/434、panel GUI e2e 35/35
- 語料授權洗白：Norvig count_2w（授權未明）退役；英文 bigram 改 Leipzig CC BY 4.0 + Tatoeba CC BY 2.0；英文詞表改 Tatoeba CC BY 2.0

## [0.5.4]

### 方案 C:lite/full SKU 合併＋精靈引導擴充
- **lite/full 雙安裝包合併為單一 `Yabomish-<版號>.dmg`**:兩者本就同一 binary(僅 installer 焙入鍵差),語料等級改為首次精靈選擇——安裝時不再有版本抉擇
- **精靈 P3 新增「聯想語料」三選**:基本款(~15MB)/全量(~100MB 含 28 部專業詞典)/暫不使用(none=不下載,已裝語料照用);同款選擇器同步進「偏好設定 → 聯想」事後可改
- **lite→full 升級路徑修復**:DataDownloader 記錄 downloadedCorpusVariant,已裝基本款改選全量時自動補差量下載(舊版 isDataAvailable 永真、升級壞死);語料網址/雜湊由 static-let 改 computed 隨鍵重讀
- **精靈 P3 新增「AFM 停頓補全」開關**(僅 macOS 26+ 顯示):預設關,隨時可改
- **精靈美化+快速模版**:字級放大(內文 15pt)、版面 560×540;P4 快捷鍵改 kbd 膠囊雙欄;P3 快速模版三枚(傳統純粹/推薦/文書工作)一鍵套用聯想+方向鍵組合,帶選中態即時連動
- 文件同步:README/usage/site 雙包敘事改單包+精靈引導 - 2026-12-23

### 新增

- **啟動精靈從「純說明」升級「首次設定」**：新增第 3 頁真正寫入偏好——中英切換鍵（Shift 快按/⇪ Caps/兩者/不用）四段選、聯想輸入總開關、方向鍵瀏覽聯想候選開關；首日痛點不必再自己翻設定頁
- **精靈變體分流**：nano（MINIMAL）快捷鍵頁不再教編譯期不存在的注音反查（`,,ZH`），與 `,,` 指令說明的變體處理一致；nano 首次設定頁同步省略無消費者的聯想開關

### 修正

- **精靈「登出再登入」降級**：從獨立必填頁改為加入輸入方式頁的故障排除附註（找不到再登出）——現代 macOS 動態註冊多數不需要，少一道心理門檻；快捷鍵教學行加註「預設,可改」

## [0.5.3] - 2026-12-23

### 新增

- **AFM 建議顯示秒數**：設定頁可選 不清除／3 秒／6 秒（預設）／10 秒——ghost 不再無限期佔著候選窗；timeout 到點連 re-arm 快取一併殺，退格無法復活已過期的建議
- **按鍵活動即消 AFM ghost**：打字中 ghost 出現後，任何按鍵——字母、shift、數字——先消滅 ghost 再走正常輸入流程

### 修正

- **方向鍵劫持有解**:新增「方向鍵瀏覽聯想候選」開關(預設開＝維持現狀)——關閉後,打完字的純聯想態下方向鍵直接穿給 app 並關候選窗,試算表/編輯器移游標不再被劫;組字中導航、數字選字、滑鼠點選皆不變
- **AFM ghost 劫持數字鍵**：空組字時 ghost 佔滿候選窗，打完字接著打 345 之類的內容被當成「選第 N 個候選」吃掉——數字鍵回歸內容本義，ghost 顯示中不再可選；**接受路徑僅餘滑鼠點**（Enter/Space 原本在空組字時就不接受 ghost，行為不變）
- **ghost 接受後旗標殘留**：滑鼠點選 commit 時同步清旗標，避免下次按鍵多跑一次無謂的清除

### 工程

- issue #1 衛生批次落地：CI 上線（macOS runner 跑 401 測試）、controller 三刀拆檔（2044→1279 行）、ContextProfile 單一入口、print→os_log、as!→as?+guard、`.research/`/`nano-e2e/` 移出版控（遷移備份失敗留痕、encode 顯式化一併入列）

## [0.5.1] - 2026-12-22

### 新增

- **固定窗碰撞迴避三檔**：終端機等貼底輸入場景，固定候選窗不再蓋住正在輸入的那一行——設定頁可選不迴避／自動抬升（預設）／暫轉隨游標，抬升間隙 0–40px 可調；碰撞偵測採嚴格 2D 交集＋水平 8px 預判，置中窗左緣打字不再誤觸，字真的蓋到才動
- **`,,RP` 歸位指令**：打字中隨時把固定窗喚回預設位中央、偏移偏好重置——拖飄了不用進設定
- **拖拉即關迴避**：手動定位優先於自動化——拖拉固定窗後自動關閉碰撞迴避（設定頁可隨時重新開啟）；順修拖拉誤點空白處把抬升位置當家位寫回的邊界 bug
- **啟用時輸入模式政策三檔＋per-app 記憶**：切回 app 時可選一律中文／一律英文／記住各 app（預設）——密碼欄、終端機場景不再每次手動切；改每次啟用按 bundle-id 重查記憶表，廢除實例留存依賴，交付按來源分級（回聲／啟用交付／選單意圖）

### 修正

- **設定程式打不開、不會動**：安裝換檔不殺舊實例，`open` 去重喚醒的是半殘殭屍而非新 binary——dev／nano／stable 三條安裝路徑全部補上精準殺程（SIGTERM→死亡確認→逾時升 -9；stable 路徑按 `-prefsSuite` 參數區分，不誤殺 dev/nano 實例）
- **install 只複製不編譯的隱患**：新增 binary 新鮮度檢查——源碼比 binary 新時大聲警告「將裝到舊版」；CLI install 路徑統一走 `do_install` 正門
- **DMG 安裝器同款修復**：`root_install.sh` 換檔前同補精準殺程——舊版升級安裝時若設定程式開著，不再產生殭屍實例
- **設定程式重開補救**：最小化（黃鈕）的窗重開時正確復原；螢幕配置變更後落在螢幕外的窗自動拉回主螢幕中央
- **設定程式佈局自主**：棄用 NavigationSplitView 改手排——根除 macOS 26+ 強制注入、按了沒反應的側欄切換死鈕（系統 layer-backed 注入，公開 API 無法移除）

## [0.5.0] - 2026-12-17

:::note 0.5.0-beta.1 說明
beta.1 先行 build-only 內部散佈（zip，未公證）驗證英文 AFM／中英分色與 nano 設定程式；本正式版走 DMG＋公證流程。英文 AFM 與中英分色僅 dev 實測，自動化測試未覆蓋（見下「已知限制」）。
:::

### 變更

- **nano 接通偏好設定程式（MINIMAL 編譯變體）**：共享管理程式回歸——`YabomishPrefs` 源碼既有 `#if MINIMAL` 分頁（聯想／詞庫／專業詞庫整頁不顯示），比照 dev wrapper 模式安裝至 `~/Applications/YabomishNanoPrefs.app`，launch 以 `-prefsSuite` 指 nano suite；nano 選單加「偏好設定⋯」、`,,P` 在 nano 同步復活。候選窗字級修復一併入列：右鍵字體大小依模式寫 `fontSize`/`fixedFontSize` 對應鍵（修 cursor 模式調整無效）

- **nano 恢復統一編譯線（`tools/release.sh nano`／`yabomish.sh build nano`，`-DMINIMAL`＋身分替換，版號隨 stable）**：同批補邊界紀律：controller `menu()` 編譯期分岔（nano 自給 匯入字表⋯／輸出簡體中文／自動送字）、`outputSimplified` 全鏈（IMEPreferences＋Prefs Snapshot＋遷移鍵＋static accessor）、`InputEngine._commitText` 輸出層 t2s（只轉送出文字，學習／字頻留原字空間）、引導文案 variant 分岔、閘門由 runtime-bid 遷移至編譯期 `#if MINIMAL`。種子已降為收成參考（`.research/nano-seed-20261216/`），不再是出貨線
- **邊界收束：LLM 指令（`,,AI`／`,,PR`／preset）、注音／拼音／同音字／七模式切換在 MINIMAL 編譯期剔除（契約 `tools/variant-matrix.yaml` v3）；nano 資源豁免 zhuyin_data/pinyin_data/char_freq 三份 JSON（-610KB）；`,,H` 說明隨變體分岔**

### 修正

- **語料下載退避死鎖（`DataDownloader`，0.4.15 引入）**：退避期早退路徑漏解非遞迴 `downloadLock`——首次進入退避後鎖永久持有，下一次 `isInBackoff`/`ensureData` 呼叫在主執行緒永遠卡住，輸入法整個無回應（語料未就緒的機器必現）。另補：退避公式改單一實作（原測試只驗到測試副本）、`isDownloadInProgress` 外露避免下載進行中重複彈「下載聯想語料中…」toast
- **AFM 跨 session 漏出（0.4.14 引入）**：AFM 狀態原為 static 且只在作用中 session 的 deactivate 分支清理——A app 在途的補全可在 B app 彈出候選窗、A 的快取建議可在 B 退格 re-arm、`,,AFM` 語境跨 app 殘留。改為 per-instance（僅作廢計數 `_afmGen` 保持靜態），activate/deactivate 所有分支一律作廢清理，送出前加 `activeSession === self` 守衛
- **AFM 多道守衛**：密碼欄位（Secure Event Input）不再觸發/顯示/快取 AFM 建議（此前會把密碼語境送模型並在安全欄位彈窗）；英文模式不再觸發與顯示；re-arm 改要求語境完全相符（此前語境已變仍可能重顯舊建議，一個數字鍵就誤送）；snippets／同音／注音／`,,H`/`,,LH` 傾倒等送字路徑補齊語境記帳
- **權限對話框反覆重問——改用穩定簽名**：所有二進位原為 ad-hoc 簽名，TCC/鑰匙圈授權以 cdhash 記憶，每次 build 視為全新 app，螢幕錄製／自動化／鑰匙圈 ACL 每裝一次版就重問。`yabomish.sh` 改在 build 尾端以使用者鑰匙圈的 Developer ID（自動偵測，`DEVELOPER_ID` 可覆寫）簽署 IM 與設定程式，安裝僅複製驗簽、不再 sudo 重簽 ad-hoc；`tools/all_platforms.sh` 同步移除 ad-hoc 重簽並修正 `.appbuild` 路徑
- **`FreqTracker` 閒置排程收斂**：unigram/bigram/trigram 三條路徑原各自由 cancel+重配 DispatchWorkItem（每字元 3 次配置），改單一自排程工作項依最後記錄時間觸發，flush 語意不變
- **AFM 設定小修**：`afm` 列入保留前綴（preset/text 自訂不再被內建吃掉或吃不掉）；AFM 未開啟時 `,,AFM`/`,,AFMR` 提示而未存語境；`afmCandidateCount` 載入與 PrefsStore getter 補夾限；聯想頁移除重複分隔線
- **`release.sh` 資源檢查補強**：`-f` 改 `-s`（0 byte 檔不再誤過）＋補 `tables/` 目錄檢查

### 新增

- **AFM 英文續寫（需手動開啟，預設關）**：聯想頁「AFM 英文續寫」開啟後，英數模式停頓且組字已空時系統小模型改以英文指示續寫（詞界 40 字截斷、變體提示雙語）；詞中不搶英文聯想候選窗。英文送字經 `recordExternalCommitForAFM` 補記帳（含詞界空白），混打中英後 AFM 語境不再缺字；高熵混串觸發安全護欄拒答時以純 ASCII 尾段重試一次，模型 meta 回應（拒答/自我介紹）過濾不進候選。需 macOS 26 以上；MINIMAL（nano）不含
- **中英分色（候選窗頁「英文候選」）**：英文聯想與英文 AFM 續寫樣式可獨立覆寫（字色／字體／固定窗透明度），「中英樣式一致」鎖定時全跟中文；逐項漸進覆寫，空值沿用中文設定。選鍵改取候選同色降 alpha 0.55（次要色），選鍵與候選內容間空一格
- **nano 設定程式隨包出貨**：`release.sh nano` 同步建置 MINIMAL prefs wrapper 並內嵌安裝器，安裝後複製至 `~/Applications/YabomishNanoPrefs.app`（使用者層、免 sudo），修「DMG 版 nano 選單有偏好設定入口但點擊找不到程式」
- **`release.sh` build-only 模式（`NO_DMG=1`）**：建置＋簽署安裝器後以 `ditto` 打 zip（保留簽章），跳過 DMG/pkg/公證；beta 內部散佈用，正式版仍走 DMG 流程

### 已知限制

- 英文 AFM／中英分色僅 dev 實測，無自動化測試覆蓋（控制器不在測試編譯範圍）；語境尾端為全大寫／數字／重音字時的語言判定、meta 過濾假陽性待驗
- 中文模式標點/數字直送路徑不記入 AFM 語境（刻意，避免改變純中文觸發節奏）；純中文語境無 ASCII 尾段時護欄降級不適用、靜默丟棄
- 手冊（網站／`docs/usage.md`／README）已於本版前同步 nano prefs、右鍵選單雙模式、英文 AFM 與中英分色，並補候選窗與右鍵選單實圖；游標模式右鍵選單與 nano 輸入法選單截圖待真人補拍

## [0.4.15] - 2026-12-14

### 修正

- **語料下載加固：HTTP status 檢查＋失敗退避（`DataDownloader`）**：下載任務先驗 HTTP 200–299 才進 SHA-256 與解壓——Release 尚未發佈／資產不存在回 404 時，不再把錯誤頁面誤判為「SHA-256 不符」並反覆重試；連續失敗採指數退避（30 秒起、倍增、上限 5 分鐘），成功後歸零；退避期內不再彈「下載聯想語料中…」toast、也不發網路請求（行程重啟歸零）。打字／查碼／繁簡轉換不受影響

## [0.4.14] - 2026-12-14

### 新增

- **AFM 停頓補全（自動成句，預設關）**：設定程式「聯想」頁開啟「AFM 停頓補全」後，停頓片刻（可選 0.6／1.2／2.0 秒，預設 1.2）若組字已空，系統小模型（Apple Foundation Models，本機運行）依最近語境（最多 64 字）續寫或建議下一句開頭，候選以聯想列顯示、數字鍵選用。候選數可選 1–3 條（預設 2）；「AFM 下一句建議」開啟時改建議下一句開頭（12 字內）；退格刪至空字時 30 秒內依快取重顯建議，不重呼模型。需 **macOS 26 以上**且模型可用；未開啟零行為變化。極簡／nano 版（`-DMINIMAL`）不含此功能
- **會話語境指令 `,,AFM〈文字〉`／`,,AFMR`**：`InputEngine` 新增 `,,AFM` 會話級語境設定（僅個人記憶體保存，不存檔，上限 60 字；切換 app／window 即失效，`,,AFMR` 回預設）。inline 組字只能收 ASCII，中文語境需經浮動窗貼上，空指令時 toast 說明用法

### 修正

- **DMG 漏抄 `english_10k.txt`（issue #26）**：`tools/release.sh` 核心資源清單漏列 `english_10k.txt`，v0.4.13 Full／Lite／nano 三包 DMG 內皆缺檔，英文聯想讀不到詞表、只剩 `+前綴` 虛候選；原始碼安裝（`yabomish.sh`）不受影響。現兩支腳本清單對齊，並於打包前加資源完整性檢查，缺任一核心資源即中止建置
- **CINM v1 `entryCount` 遮罩（`82a5cf6`）**：header 第 7 byte 同為 version 與 `entryCount` u32 最高位元組，v1 bin 讀回恒多 16,777,216 條並被界限 clamp；解析時先讀版本再遮罩高位元組。v0 bin 不受影響
- **AFM 跨 session 清理與快取保留（`69383b6`、`4279051`）**：切 app 時作廢在途 AFM 工作並清快取與會話語境，避免 A app 建議跳進 B app；`engineDidAFMSuggest` 不再預清快取，「退格 re-arm」才真正生效；變體迴圈每輪與寫快取前複檢代次與組字狀態；`afmPauseSeconds` 載入夾限 0.6–2.0 秒；trigram 記錄補齊閒置重建排程，低頻個人詞不再卡在 pending 未寫入檔案
- **字頻閒置重建（`FreqTracker`）**：送出後 30 秒無新記錄即把 pending 批次寫入檔案（debounce）；unigram／bigram／trigram 三條記錄路徑一致，改善低頻詞（如剛學的新詞）延遲生效

### 變更

- **nano 選單移除「偏好設定⋯」入口（`2cd6936`）**：nano 無偏好設定程式且與 stable suite 隔離，輸入法選單不再放入口（`menu()` 與 `openPrefs()` 雙閘門），避免點擊無效或誤寫其他 suite

## [0.4.13] - 2026-12-03

### 新增
- **語料清單版本推進**：`corpus_manifest.json` 0.3.65 → **0.4.10**——lite（11 檔）/full（47 檔）語料包上傳至 v0.4.10 Release（新增資產），原始碼安裝與首次打字下載改抓新版語料；離線打字、查碼、繁簡轉換不受影響
- **nano 版 DMG**（`./tools/release.sh nano` → `Yabomish-<版號>-nano.dmg`）：極簡二進位（`-DMINIMAL`，無聯想、無詞庫、無 AI）＋無偏好設定程式——只裝一個輸入法，約 2MB、無語料無網路下載，打字／查碼／繁簡轉換全離線。以「Yabomish nano」獨立輸入法身分（`YabomishNano.app`，bundle ID `…YabomishIMNano`）安裝，與 stable 並存互不干擾（資料目錄 `YabomishNano` 各自獨立）；圖示為描線版 logo（`assets/logo-shrimp-outline*.svg` → `icon_nano.tiff/.icns`，menubar 走 template 遮罩深淺色自動適配）。原始碼安裝對應 `./yabomish.sh build nano`／`YABOMISH_NANO=1 ./yabomish.sh install`
- **拇指提示升級**：候選窗底部角落顯示色點，位置＝這次該按的拇指（左下＝左手拇指、右下＝右手拇指），左右手顏色自訂（`spaceThumbHintLeftColor`/`RightColor`，預設橘黃/青綠）；「顯示時機」新增 `spaceThumbHintMode`（`cursor` 僅隨游標＝預設 / `always` 固定窗也顯示）；色點改放底部保留條帶（點徑＋8pt），不再壓到直排最後一列「0」標籤


## [0.4.12] - 2026-11-05

### 新增
- **AI 設定精靈**：首次進 AI 分頁自動偵測可用 AI（Apple Intelligence 內建 fm／本機 ollama `:11434`、LM Studio `:1234`／雲端服務商），選卡片→最少欄位→送一句實測；完成後可「重新執行設定精靈」，也可跳過直接手動設定
- **一鍵指令綁專屬 AI 來源**：每列可選 跟隨預設／Apple Intelligence／偵測到的本機服務／雲端；commands.json 新增 `"ai": {mode, command, baseURL, model, apiKey}`，缺欄位回落全域設定（`CommaCommandRunner.PresetAI` → `requestLLM` → `runAIHTTP`/`runAICLI` 全鏈路）
- **匯入預設範本**：一鍵指令刪光後可一鍵救回 code／fy／ig／th 四組內建範本
- **已存端點管理**：AI 分頁新增「已存端點」——名稱／Base URL／模型／API key 存 `ai-endpoints.json`；一鍵指令的「AI 來源」選「端點：〈名稱〉」即以參照使用（`"ai": {"endpoint": "名稱"}`），改網址／模型時所有引用自動更新
- **API key 存系統鑰匙圈**：頂層 API 連線與各端點的 key 寫 macOS Keychain（`AIKeychain`，service `com.yabomish.aikey.<suite>` 依資料目錄隔離 dev/stable），不寫入檔案；plist 舊值自動遷移，commands.json 支援 `"keyAccount"` 參照（仍相容明文 `apiKey`）；IM 首次讀取由系統彈「總是允許」對話
- **雲端風險提醒**：API 服務區與文件註明——prompt／{clip} 會經過服務商伺服器，中國端點有記錄與監管風險；建議敏感內容綁 Apple Intelligence／本機端點，雲端挑平價模型並設每月上限與 key 到期日
- **進階 body 參數（extra passthrough）**：API 連線新增「進階參數」欄（JSON 字串），preset `ai` 欄也可寫 `"extra"`／endpoint 也可寫——原樣灌進 chat.completions body，各家 effort/reasoning/thinking 自行對應；`model`/`messages` 保留鍵不給覆寫。preset.extra > endpoint.extra > 全域 aiExtra
- **搜尋欄去半透明 mask**：macOS 27 把導覽欄的 Liquid Glass 渲染成半透明罩蓋住清單列（且與 ContextBar 疊兩層毛玻璃）——搜尋欄底層改固定純色底，`visualEffects` 的 glass 只留給內容區
- **AI 分頁收斂 provider 概念**：「服務商」picker 拿掉，統一成「已存端點」——目錄新增按鈕直接長出一列端點，每列「套用為連線」原子搬移 URL/model/key（無 key 端點會清掉 default，避免 stale 雲端 key 外洩到新端點）；頂層區改名「預設 API 連線」+「存為端點…」橋
- **完整版「關於」與 View 選單**：完整版側邊欄出現「關於」，搜尋「版本」可導向；兩個版本的 View 選單都有 AI 項目。
- **聯想層完整順序**：拖拉出的四層順序（詞級、詞庫、字級、Emoji）以 `suggestLayerOrder` 保存，語境也會一起保存。沒有這個鍵的舊設定沿用原本的策略推導。

### 修正
- **外框是「內框」**：`strokeWidth` 負值描邊畫在字形輪廓中央（內側吃掉填色、字變肥）——新 `OutlinedLabel`（Shared/）兩段式繪製：先空心描邊（寬 ×2 補回外側半邊）再純填色蓋掉內側；候選窗 labels／fixedLabel／模式提示 HUD／設定預覽全數改用；手動 `draw(in:)` 不換 `attributedStringValue`，避免重繪風暴；hc 陰影（`label.shadow`）在填色 pass 以 CGContext 補
- **AI 分頁白話化**：模式改「本機指令／API 端點」，argv 術語改口語，preset 改名「一鍵指令」並加欄標，Base URL／API key 說明改「雲端必填、本機可留空」
- **候選字數字標改半形**：`keyLabel` 移除全形映射（`１` 的 ink 置中在 em 格，視覺上比 ２３ 靠右）；Prefs 預覽字串同步半形
- **偵測 race**：精靈偵測原 DispatchGroup + 背景_queue append 同一陣列——改 async/await（`async let` 兩埠並行、0.7s 逾時、MainActor 組裝）；`ollama` 無模型時 subtitle 退化不塞空字串進 `aiModel`；採用本機服務時 suppress `providerID` 改 "custom"，避免之後 onChange 蓋掉
- **觸發碼規則（一鍵指令）**：觸發碼改為 4 至 16 個小寫英文字母，1 至 3 碼與單字母不可用。存檔前檢查字表、快捷碼、其他指令與保留碼，有衝突就不存檔。
- **快捷碼與字表**：快捷碼固定 4 碼，與字表或指令同碼的快捷碼無法新增，匯入時略過並列出。
- **設定包匯入檢查**：匯入前檢查每個鍵，觸發碼不合規或與快捷碼同碼時整包不寫入，最多列出 5 個問題鍵。
- **預設範本**：內建一鍵指令範本改為 10 組 4 碼以上空碼（fany、zhen、jpzh、defn、wenb、gwen、summ、insg、thrd、code），取代舊的 2 碼範本。

## [0.4.11] — 2026-10-31

### 修正
- **inline `,,AI〈prompt〉` 打進 no-op**：為 `engineDidRequestLLM` 加預設參數的版本不滿足 `InputEngineDelegate` protocol 見證，engine 內 inline 分支走到空實作；還原 protocol 簽名，補打內容改經私有 `requestLLM(_:embeddedClip:)` 傳遞
- **`,,AI` stale 結果靜默丟棄**：送出後切 app／換 client，回傳結果原被吞掉——現在一律寫剪貼簿＋toast；`llmGeneration` 改 static，多 controller 實例共享代次，新請求真正作廢舊的
- **`{clip}` 剪貼簿重複／誤附**：改傳 `embeddedClip` 快照參數（取代 `contains(clip)` 字串比對——使用者編輯過文章也不再誤判）；`runAIHTTP` 不再自動附剪貼簿——`{clip}` 是唯一的剪貼簿入口
- **`aiAPIMode` 非 `chat_completions` 靜默 4xx**：HTTP 送出前先檢查 api_mode，回「尚未支援」明確錯誤
- **`install` 的 `.prev` 幻影註冊**：rollback 備份放 `Input Methods` 內會被 TIS 掃成同 bundle ID 的第二個輸入法來源（輸入法選單長出兩個 β）；`.prev`／`.rollback-tmp` 移進 `~/Library/Application Support/Yabomish`，rollback 新舊位置都認
- **`PresetPickerPanel` 0 鍵失效**：數字鍵只到 9，0 鍵現在對應第 10 列（1-9 直選慣例延伸）
- **`InputEngine` 778-787 死碼**：`,,AI` 相鄰的重複 block 移除
- **`,,AI` 雙「生成中」toast**：inline 路徑與浮動窗各自噴 toast，去重
- **`,,PR〈未知碼〉` 無後續動作**：toast 提示後自動開 preset 選單
- **送出時補「AI/fm 生成中…」toast**：與「下載聯想語料中…」同 0.6s 慣例
- **`AITab` provider picker 回選**：依 `aiBaseURL` 自動選回對應 provider 選項
- **`install` 的 `.prev` 提示永不顯示／uninstall 遺留備份**：安裝成功訊息仍檢查舊位置，改查 `USER_DIR`；uninstall 一併移除 `USER_DIR` 內 `.prev`/`.rollback-tmp`
- **測試套件編譯失敗**：`isSameSoundMode` accessor 在 504e3f5（0.4.5）被移除但測試仍在用——恢復唯讀 accessor

## [0.4.10] — 2026-10-31

### 修正
- **`runAIHTTP` 的 `{clip}` 重複送入**：preset 樣板已把剪貼簿拼進 prompt 時，HTTP body 不再附加第二份（`prompt.contains(clip)` 檢查）
- **ShortcutTab 移除舊「AI 指令」區塊**：設定只剩 AITab 單一入口
- **min build 補 AI 分頁**：`,,AI`/preset 在 min 也編譯，設定程式側邊欄一併出現（非 min 也照用）

## [0.4.9] — 2026-10-30

### 新增
- **AI 分頁（設定程式新頁面）**：管理 `,,AI`/`preset` 的後端——
  - **CLI 指令樣板**（`aiCommand`）：預設 `/usr/bin/fm respond {prompt}`（macOS 27+ Apple Intelligence）；可換 ollama/llama.cpp/claude 等任何「接 prompt、吐 stdout」的 CLI
  - **HTTP Provider**：OpenAI Chat Completions 相容端點——`aiBaseURL`/`aiModel`/`aiAPIKey`（存本機 plist、GUI 遮蔽顯示）。Provider 下拉從 **models.dev catalog** 自動帶 base URL + 模型清單（~233 個 provider，含 OpenAI/Anthropic/Google/OpenRouter/opencode-go/ollama-cloud…），自訂端點直接填（如 `fm serve` → `http://127.0.0.1:11434/v1`）
  - **Preset 編輯器**：commands.json `type:"preset"` 條目的 GUI——key=指令碼、name=顯示名、prompt 樣板（`{clip}`/`{input}` 佔位符）；儲存即時生效（prefsChanged → IM debounce 重讀 commands.json）
- **同步資料夾 GUI**（關於 → 同步資料夾）：`syncFolder` 改為可選目錄（NSOpenPanel）——字頻/查字歷史同步到 iCloud Drive 或 Dropbox 等多機共用，留空不同步

### 修正
- **prefsChanged 連帶重讀 commands.json**：preset/自訂指令在 GUI 編輯後不用 `,,RL` 或重開機也生效（0.5s debounce 與詞庫重載共用）
- **preset 前綴比對順序**：移到 expandText/tryExecute 之後——自訂指令完整名永遠優先（preset `s` 不會吃掉 text `ss`）

## [0.4.8] — 2026-10-30

### 新增
- **preset 指令（commands.json `type:"preset"`）**：commands.json 新增 `type:"preset"` 條目——`{"ig":{"type":"preset","name":"IG 貼文","prompt":"…{clip}…{input}…"}}`。preset key 本身就是指令——`,,IG` 或 `,,IG〈補打〉` 直接命中（最長前綴比對、殘餘代入 `{input}`）；`,,PR` 開數字鍵浮動選單瀏覽全部 preset（↑↓/數字鍵選、Esc 取消），`,,PR〈碼〉` 亦可前綴啟用。樣板 `{clip}`=當下剪貼簿、`{input}`=補打內容，選中後進 `,,AI` 浮動窗可再編輯才送出。適用「貼上文章→社群文」「貼上程式碼→解說」等 skill-per-shortcut 流程。**內建指令優先**：preset 命名 `ai`/`pr`/`p`/`v`/`c`/`to`/`zh`/`pys`… 開頭的會被內建吃掉（例如 `zh` 永遠是注音切換），key 建議避開內建名
- **`{clip}` 佔位符進 `aiCommand` 樣板**：argv 樣板除 `{prompt}` 外新增 `{clip}`（當下剪貼簿全文），CLI wrapper 可自排 context 位置（如 `pi -p "Ctx:{clip} {prompt}"`）

### 修正
- **`,,P` dev 變體開錯 prefs app**：engine 的 `,,P` 分支寫死 `/Applications/YabomishPrefs.app`，dev 用 `,,P` 調偏好寫進 stable suite 導致「調了沒反應」；改依 bundle ID 選 `~/Applications/YabomishDevPrefs.app`（選單「偏好設定⋯」已在 7c75658 修過，這次補 `,,P` 路徑）
- **選單「偏好設定⋯」dev 變體同病**：`openPrefs` 亦寫死 stable app 路徑（0.4.7 後、0.4.8 前 commit）；現在一併依 bundle ID 選對 app
- **`,,AI` prompt 窗鍵盤剪貼失效**：IM 是 `LSUIElement` agent 沒有 Edit menu，`NSTextField` 的 Cmd+C/V/X/A 走 menu 搜尋全失敗；`LLMPromptPanel` 攔 `performKeyEquivalent` 轉送 field editor，鍵盤剪貼恢復（右鍵貼上原本就可）

## [0.4.7] — 2026-10-30

### 變更
- **指令改名 `,,LLM` → `,,AI`**：更短好打；`llmCommand` 偏好鍵同步改 `aiCommand`（舊 `llmCommand` 值不帶入，回預設 `fm`）。`hasPrefix("ai")` 會吃掉 commands.json 名為 `ai` 的自訂指令——內建優先，如需自訂請改其他名

## [0.4.6] — 2026-10-30

### 變更
- **`,,LLM` 改為獨立浮動輸入窗**：0.4.5 的 inline 💬 組字框只能收 ASCII——中文 prompt 打不出來；改為 key-capable `.nonactivatingPanel`（不搶 client 焦點，打字仍在原 app 的輸入法 session），內嵌 `NSTextField` 可用任何輸入法打字、含空白與標點，Enter 送出、Esc/失焦取消。`,,LLM〈prompt〉` 直寫保留
- **`,,LLM` 指令可配置 `llmCommand`**：argv 樣板（`{prompt}` 佔位符，第一欄可執行檔；沒寫 `{prompt}` 時 prompt 追加最後一欄），預設 `/usr/bin/fm respond {prompt}`，可換 ollama/llama.cpp/claude 等 CLI；無路徑執行檔走 `/usr/bin/env` PATH lookup。設定程式「快捷碼 → LLM 指令」可編輯

## [0.4.5] — 2026-10-30

### 新增
- **`,,LLM` 本機 LLM 生成送到游標處（Apple Intelligence `fm`）**：兩種用法——`,,LLM` 進第二層 prompt 輸入框（💬 前綴顯示、可含空白、Enter 送出、Esc 取消），`,,LLM〈prompt〉` 直寫即送；非同步呼叫 macOS 27+ 內建 `/usr/bin/fm respond`，30 秒 watchdog；完成時原 client 仍是當前 session 才 `insertText`，焦點已切走改放剪貼簿 + toast。`InputEngineDelegate` 新增 `engineDidRequestLLM`（協定 extension 預設 no-op，iOS/Android 不受影響）
- **候選窗拇指提示 `spaceThumbHint`（預設關）**：組字時依最後一碼的 QWERTY 手別在候選窗角落顯示色點，提示用對側拇指按 Space——左手碼 → 右下青綠點、右手碼 → 左下橘黃點；僅 `composing` 非空時出現；設定程式「候選窗 → 拇指提示」可調透明度與點徑

### 修正
- **menubar/輸入源圖示空白方塊**：`icon_dev.tiff`/`icon_en.tiff` 原是黑底徽章，輸入源選單把圖示當 template 遮罩整塊塗平、字形不可見；改產透明底純字形（β／A），`icon_en.tiff`（A 徽章）同時修好；此圖示不代表 menu bar 會隨中英模式切換（見 0.4.0 更正）
- **dev 偏好設定寫錯 suite**：dev 設定程式 wrapper 因 Xcode 27.2 搬走 `libSwiftUIMacros.dylib` 而 build 失敗、二進位被清掉，使用者改開 stable 設定程式把設定寫進 stable suite；`yabomish.sh`/`release.sh` 補 `-load-plugin-library`（存在才下旗標），並讓 dev 版號帶 `-dev` 後綴與 stable 區分

## [0.4.4] — 2026-10-30

### 修正
- **設定程式側邊欄開關按鈕不再出現**：macOS 26 把 NavigationSplitView 的切換鈕塞進 titlebar accessory（`.toolbar(removing: .sidebarToggle)` 與 `window.toolbar = nil` 都攔不到）；改以 `columnVisibility: .constant(.all)` 常數綁定，從根源不產生收起 affordance，側邊欄恆顯示

### 其他
- README：設定程式截圖重截為 12 頁新介面、誌謝加入貢獻者（plateaukao、jackyhuang72）

## [0.4.3] — 2026-10-29

### 變更
- **輸入法名稱統一為「Yabo」並移除「切換顯示」設定**：fn 切換器／輸入法選單的名稱是 TIS 註冊資料（`InfoPlist.loctable`），靜態、偏好無法變更——「切換顯示」實際只影響 0.6 秒切入 toast，易誤解為失效。移除該設定（`switchDisplay` 偏好鍵、設定頁區塊、搜尋索引），toast 與註冊名一致顯示 Yabo；dev 變體顯示「Yabo β」
- **修正 stable 輸入法選單誤顯示「YabomishIM」**：`yabomish.sh` 的 loctable sed 沒有 dev 守衛，stable 的顯示名也被改寫成執行檔名；改為 stable 原樣複製、僅 dev 套用改名。**更新需移除重加輸入法**才會刷新 TIS 註冊名

## [0.4.2] — 2026-10-29

### 變更
- **圖示改彩色版**：中＝彩色炸蝦（Twemoji fried-shrimp 原色剪影，`assets/menubar-friedshrimp-color.svg`）、英＝A、dev＝β 黑底白字徽章，皆為 16+32px LZW TIFF；`TISIconIsTemplate` 改 **false**——fn/Globe 切換 HUD 以全彩渲染（實測橘紅鮮明），menubar 系統會去飽和呈灰橘混色、形狀清晰；`tools/make_icons.swift` 統一產生；NOTICE 署名同步（menubar 蝦形回歸 Twemoji CC-BY 4.0、A/β 徽章自製）

## [0.4.1] — 2026-10-29

### 變更
- **menu bar／fn 圖示重做（單色版）**：棄用炸蝦剪影原檔（`scale(14.22)` 填滿整個 canvas 無留白，16px 成一團黑塊）——幾何修正為 78% 置中（`assets/menubar-friedshrimp.svg`）、白色切口線以亮度臨界打成真 alpha 洞，重產 16+32px template TIFF（LZW、無抗鋸齒硬邊）；en=A、dev=β 徽章；`tools/make_icons.swift` 產生器納入版控
- **修正 macOS 27 menubar／fn 圖示顯示白色佔位方塊**：根因是 `tiffutil -cathidpicheck` 產出的 TIFF 兩幀都是 72dpi，而 macOS 27 要求 Aqua 標準的 72+144 dpi 1x/@2x 配對才把檔案視為單一 16pt 圖示——配對不成直接回退佔位圖示（macOS ≤15 對 72/72 寬容，升級後才爆）。`make_icons.swift` 產出後將 @2x 幀 XRes/YRes 改寫為 144（比照 Apple 官方 TIFF 的 tag 佈局），dev 實測 β 徽章正確渲染。先前「系統不解碼第三方圖示」的判斷錯誤，並非平台回歸
- 移除已廢 `icon_left.tiff`／`icon_right.tiff`（蝦頭方向功能於 9c8f035 移除後即無參照）

## [0.4.0] — 2026-10-29

### 新增

- **中英切換鍵可選 Shift／Caps Lock／兩者／全都不用（issue #18）**：新偏好 `englishToggleKey`（`shift` 預設／`capslock`／`both`／`none`），偏好設定「輸入」分頁提供四張選項卡。選 Caps Lock 時 ⇪ 變專用切換鍵：IOHID 強制把系統鎖定壓回 off（LED 不亮、`.capsLock` flag 不殘留大寫語意），IOHID 不可用時退回每次按壓切換＋遮罩保證不產生大寫；Shift 的暫時英文、萬用碼、符號等修飾鍵功能不受影響；選「全都不用」時英文僅從輸入法選單點選、`.capsLock` 恢復正常大寫語意。macOS 會丟棄過快的 ⇪ 輕點，UI 已註明「稍長按」
- **密碼／安全欄位放行選項 `allowSecureInput`（預設關）**：macOS 安全輸入（密碼欄、Keychain 對話框等）啟用時，預設輸入法暫停、按鍵原樣送達；某些 app 會卡住安全輸入不放導致無法輸入，開啟後可強行使用。**無論是否開啟，安全期間 `debug.log` 與字頻學習一律靜音不寫入檔案**；暫停發生時每行程顯示一次 toast「密碼欄位：輸入法暫停」
- **YabomishDev 實驗變體與 rollback 安全網**：`YABOMISH_DEV=1 ./yabomish.sh build/install/uninstall` 產生獨立變體——專屬 bundle ID（`com.yabomishim.inputmethod.YabomishIMDev`）、app 名、XPC 連線名、`~/Library/Application Support/YabomishDev` 資料目錄與 UserDefaults suite（依 `Bundle.main.bundleIdentifier` 推導，dev/stable 偏好完全隔離），裝在 `~/Library/Input Methods` 免 sudo、不碰系統正式版；`YABOMISH_APP`/`YABOMISH_BID` 可再改名開多個測試變體。install 改保留上一版為 `.prev`，`./yabomish.sh rollback` 可雙向還原
- **中英雙輸入模式與圖示資產（issue #17；issue #50 更正）**：`Info.plist` 註冊 `ComponentInputModeDict` 兩個 input mode（中文 `com.yabomishim.inputmethod.YabomishIM` ／英文 `…YabomishIM.English`，各有圖示檔），內部狀態與 Shift 狀態經 `setValue(_:forTag:kTextServiceInputModePropertyTag)` 雙向同步，英文狀態維持 per-app。**更正（issue #50）**：實測 macOS menu bar 圖示代表整體 Input Source（整個 Yabomish），不隨同一個輸入法內部的 Shift／Caps Lock 中英模式切換；原文「右上角圖示隨中英模式切換」不成立。中英模式請以中央 HUD（中文「Yabo」／英文「A」）判讀；要 menu bar 顯示 A 需切換到系統 ABC 輸入方式
- **模式提示透明度 `toastOpacity`（30–100%）**：既有中央 HUD 提示新增透明度偏好，搭配原有 `toastFontSize`（外觀分頁「模式提示」下方「提示透明度」滑桿）
- **偏好設定程式改版為系統設定格局**：頂部 TabView 改 `NavigationSplitView` 側邊欄；內容經新元件 `SettingsPage` 置中限寬 720pt；開關型設定改 `SettingsGroupBox`+`ToggleRow` 群組列（與互斥選項卡語意分層）；卡片 desc 放寬至 3 行、選字窗 demo 加「預覽」標籤；多處 token／間距／a11y 一致性修正
- **YabomishDev 專屬 β 圖示**：dev 中文輸入來源圖示改用黑底 β 徽章（`icon_dev.tiff`），與 stable 炸蝦圖示在 menu bar 區分；英文圖示檔仍為 A
- **HUD 提示個性化（字幕式）**：`toastFontStyle`（系統／圓體／明體，明體用 Songti-TC、缺字回退系統體）、`toastTextColor` 文字色、`toastStroke` 描邊開關與 `toastStrokeColor` 描邊色（NSAttributedString 負 strokeWidth＝填色＋外框，字幕同原理），外觀分頁提供字體分段選項與 ColorPicker
- **偏好設定程式第二輪原生化**：互斥選項從大卡片改為群組列＋右側勾選記號（`ChoiceRow`）或分段控制（`SegmentedRow`）；section 標題改純文字（`SettingsHeader`）、移除圖示與橫線，群組下方小字註腳（`SettingsFootnote`）；側邊欄項目改彩色圓角圖示；「打開 debug.log」按鈕依 suite 指向正確資料目錄（dev 開 YabomishDev/debug.log）
- **視覺效果等級 `visualEffects`（完整／無，預設完整）**：介面頁新增二選一——「完整」在 macOS 26+ 啟用 Liquid Glass：HUD 中央提示改 `NSGlassEffectView`、語境膠囊與側邊欄搜尋欄套 `.glassEffect`；「無」全部改純色不透明底（HUD 用新 `SolidBackdrop`）；舊系統 `if #available` 自動回落原材質樣式，與深淺色/自動外觀獨立組合
- **模式提示字體擴充**：明體修正為正確字體名 `Songti TC`（原 `Songti-TC` 不存在、一直靜默回退系統體），新增黑體選項（PingFang TC → Heiti TC → 系統體）；候選窗頁「游標模式」區塊改名「顯示」
- **候選窗個性化（字體／字色／描邊）**：原「模式提示」頁的字體、字色、描邊、描邊色控制移至「候選窗」頁，語意擴為**候選窗與模式提示共用**（沿用 `toastFontStyle`/`toastTextColor`/`toastStroke`/`toastStrokeColor`，無遷移）；字體與顏色解析共用化為 `Shared/TextStyle`；字色鍵未明確設定時候選窗走 `.labelColor` 深淺自適應（不吃 HUD 的 `#FFFFFF` 白字預設）；反白列保留系統選取色；游標模式 `system` 風格保留等寬對齊、自訂風格走共享解析，高對比下自訂風格用對應粗體（兩模式一致）；模式提示頁僅留 HUD 專屬的字級／透明度
- **候選窗背景透明度與文字分層**：面板重構為容器＋獨立 `backdrop` 背景層——`fixedAlpha` 只作用於背景層（右鍵選單調透明度即時生效），窗體與文字永遠不透明（原實作整窗淡出連文字一起淡）；游標模式維持不透明
- **`visualEffects` 貫徹至候選窗**：「無」→新共用元件 `FlatBackdropView` 純色不透明底；「完整」+macOS 26→`NSGlassEffectView`；其餘回落原 `.popover`/`.hudWindow` 材質；HUD 的 `SolidBackdrop` 同步改用共用元件
- **偏好變更即時刷新候選窗**：`prefsChanged` 廣播時若面板顯示中，立即重套背景層並重建候選文字——固定窗常駐時調字體/字色/描邊/視覺效果/透明度不必等下次組字
- **側邊欄圖示深色自適應**：淺色維持彩色圓角底+白圖示；深色改為同色描邊圖示無底色（深色下小彩底辨識度差）；以視窗環境解析的 `colorScheme` 判定（自動模式跟隨系統）
- **炸蝦 app icon（Twemoji 改作，CC-BY 4.0 署名）**：多輪自繪迭代與 50+ 開源 icon 比對後，採 Twemoji fried-shrimp 鏡像版——墨色漸層 squircle（深淺系統外觀通吃）用作 YabomishIM `icon.icns` 與 YabomishPrefs `AppIcon.icns`；署名見 `NOTICE` 與設定程式關於頁「圖示」區
- **dev 剪影版 app icon**：YabomishDev 輸入法與 dev 偏好設定 app 的 Dock/Finder 圖示改為淺灰底黑剪影（`icon_dev.icns`/`AppIconDev.icns`），與 stable 彩色炸蝦一眼區分；build script 依 `YABOMISH_DEV` 自動換 `CFBundleIconFile`

### 修正
- **候選窗右鍵選單無法切進固定模式**（v0.1.14 起的老 bug）：`rightMouseDown` 的 `guard isFixed` 讓選單只在已固定時出現——游標模式下右鍵候選窗無任何反應，而選單標題本就設計為雙向（切換到固定位置／切換到游標跟隨），等於永遠無法從面板切進固定模式；移除 guard 雙向可叫，並在 `menuSetAlignment`/`menuSetFontSize` 的 reposition 上加 `isFixed` 守衛避免游標模式下選項把浮動窗挪到螢幕底
- **sharedDir 資料目錄誤指**（stable 快捷碼/自訂詞失效）：build script 將 `CFBundleName` 設為 app 名後，`hasPrefix("Yabomish")` 判斷讓 stable 誤用全新空目錄 `YabomishIM/`；改由 `bundleIdentifier` 末段推導（`…YabomishIM`→`Yabomish`、`…YabomishIMDev`→`YabomishDev`），顯示名與資料目錄脫鉤
- **「圓體」中文實際未生效**：`.rounded` 設計僅將拉丁字換為 SF Rounded，中文仍落回 PingFang；改為 `Yuanti TC`（系統真 CJK 圓體），缺字體時才退 `.rounded`
- **新增楷體字體選項**：`toastFontStyle` 增 `kaiti`（`Kaiti TC`→`STKaiti`），候選窗頁字型列五選
- **描邊粗細可調**：新偏好 `toastStrokeWidth`（0.5–4.0 px，預設 1.0），候選窗頁描邊開啟時出現滑桿；套用時換算為字號百分比（原硬編碼 -4.0%）
- **設定程式 Cmd+Q 失效**：app menu 的 NSMenuItem 未掛 submenu，整個 app menu 不存在；補上 `appItem.submenu = appMenu`
- **輸入法選單顯示名**：stable `CFBundleName`/`CFBundleDisplayName` 改為「Yabomish」（原「YabomishIM」）；「切換顯示」偏好實際僅控制切入提示文字，介面註腳改為誠實說明（選單名稱依 App 名稱、無法動態變更）
- **設定程式頂部半透明條遮擋內容**：`NSWindow.toolbar = nil` 會被 `NavigationSplitView` 重建的 toolbar 覆蓋、殘留半透明材質條壓在頁首；改於 SwiftUI 層 `.toolbar(removing: .sidebarToggle)` 從源頭阻止
- **menu bar 圖示空白方塊**：`sips` 產生的 TIFF 為無壓縮格式，TIS 無法讀取；改回 `tiffutil -lzw` + `-cathidpicheck` 原始管線（與舊版檔案逐欄一致）
- a11y `valueChanged` 通知改投到 `backdrop`（原 cast 已移除的 `NSVisualEffectView` contentView 導致通知永不送達）
- `TextStyle.font` 明體/黑體分支忽略 weight——具名字體改以 `withSymbolicTraits(.bold)` 補粗體（高對比＋自訂字體時真正生效）
- e2e 新增 E15 十三項：實體化 `CandidatePanel` 由視圖層級驗證明體字體/自訂字色/反白保留系統色/描邊屬性/未設色自適應/`fixedAlpha` 只淡背景層/prefsChanged 即時換背景層/`full`→玻璃層/具名字體 bold trait

## [0.3.65] — 2026-09-23

### 修正（全專案審計，43 項）

- **InputEngine**：Pin 模式 Enter 送字面 `PIN:...` 文字並污染 freq.db；autoCommit 在組字為空時誤觸發；fuzzy 展開後 `.sp`/`.sl` 鄰鍵候選被 membership 過濾丟棄；逗號指令與模式切換的邊界條件
- **CommaCommandRunner／ContextProfile**：`expandText` 回 nil 的 text 指令落到 `tryExecute` 被誤判 malformed；`isValidCode` 收緊為 `^[a-z]{2}$`（Prefs 新建 sheet 的 "a1" 類碼不再靜默失敗）；`DebugLog` 補 `0o600` 檔案權限
- **CandidatePanel／InputController／Prefs**：hover cursor push/pop 在 `isFixed` 翻轉時失衡；`NotificationCenter` observer 改用正確的 center；`prefsChangedToken` 記憶體管理
- **CINM v1 格式**：header byte 7 版本欄位＋valIdx 從 u32 擴為 8B（u32 offset＋u16 count），大表不再 u16 溢位靜默截斷；v0 bin 完全相容，Prefs 端 reader 同步
- **DataDownloader**：下載 zip 改 staging＋marker-last move（壞 zip 不覆寫 Info.plist/manifest）；`sha256` 不再整檔載入記憶體；`CC_LONG` 截斷修正
- **FreqTracker**：跨行程 freq.db 寫入補 busy_timeout；`unstable ranked.sort` 改穩定排序
- **WikiCorpus**：NER/phrase domain 排名從死偏好改為 `DomainOrderManager.allOrderedKeys()` 位置；Big5 `.cin` 靜默產空表修正；`entryCount` 無界 spin 加上限
- **YabomishPrefs**：`validateNew` 與 `isValidCode` 規則同步；`PinnedOrderSection` 讀 CINM v1；`SuggestionTab` 重置時 domainOrder 歸零；`ContextBar` generation 追蹤
- **macOS 27 簽章（issue #16）**：原始碼安裝的簽章 Identifier 曾為 `YabomishIM`（與 Bundle ID `com.yabomishim.inputmethod.YabomishIM` 不一致），IMK 拒絕 XPC endpoint、可選取但無法輸入；`yabomish.sh`／`all_platforms.sh`／`release.sh` 簽章一律帶顯式 `--identifier`，`install_im` 另驗簽章並告警
- **Quick Action 殘留移除**：`UserPhrases` 已於 0.3.62 刪除，`tools/install_quick_action.py`＋`install_quick_action.sh` 寫的 `user_phrases.txt` 已無任何 Swift 讀者；刪兩檔、清 `.gitignore` 與 `docs/usage.md` 資料路徑，並以 `--remove` 解除本機已裝 workflow

### 新增（逗號指令）

- **`,,B`／`,,F` — app 切換歷史的瀏覽器式前進後退** — Cmd+Tab 只能在兩 app 間切換（恆回最近一個），合成 CGEvent 又要輔助使用權限；改用 NSWorkspace 啟動通知自建 MRU 歷史＋游標（上限 30，只追 `.regular` app），`NSRunningApplication.activate()` 是公開 API——零權限、無切換器動畫，可連退多層再 forward 回來。到底／到頂 toast 提示
- **`,,open` 支援 bundle ID＋非零退出 toast stderr** — Command 加 `bundle` 欄位：`open -b` 不受系統語系影響（app 名會本地化）；`open` 型別改走 reportExit：stderr 背景 drain，非零退出 toast 首行，修「找不到 app 完全沒回饋」的靜默失敗

### 修正（偏好設定）

- **關窗後點 dock 圖示 SIGSEGV** — NSWindow 預設 `isReleasedWhenClosed=true`：關窗時系統釋放 NSWindow，之後 reopen 重建＋setter 再 release 一次 → double-free。修法：`isReleasedWhenClosed=false`、reopen 時視窗還在就直接 `makeKeyAndOrderFront` 不重創、局部變數建好再賦值避開半成品 setter

### 改進（偏好設定 UI，Wave1；管理程式強化，15 項）

- **視窗** — 660×540／760×520 打架統一為 800×600；View menu Cmd+1..5 切 tab（MINIMAL 對齊 4 項）
- **輸入頁** — 已匯入 liu.cin 塌成一行狀態列；固定排序／查字歷史改 DisclosureGroup 預設收起
- **聯想頁** — 用詞習慣搬語料段下；一般／專業詞庫間加搜尋框；層卡加左移／右移（鍵盤＋VoiceOver 等價路徑）；ContextBar 右鍵功能加 … 明示按鈕
- **卡片系統** — minHeight 統一 88、desc 放寬 2 行（詞庫截斷修復）、grid minimum 104→128、Domain 選中描邊加重（深色對比）
- **外觀頁** — 「字型」／「固定窗背景」分組；Slider 旁加 Stepper（鍵盤可調）；`fixedAlignment`／`fixedYOffset` 既有 keys 終於有 UI；toast step 4→2；checker Canvas 抽獨立 struct；debug.log 按鈕常駐
- **快捷碼** — 範例四條可點填入表單；內容框加 `\n` placeholder
- **語境編輯器** — Grid 取代寫死寬度；詞庫 40 項加搜尋；空名 inline 紅字
- **關於頁** — 版本列＋搜尋固定頂部；guide 改可折疊（搜尋命中自動展開）；key 寬 160→180；help.md 壓成 pointer（消除重複渲染）
- **歡迎頁** — 砍 macOS 空白頂欄 TabView 換 ZStack；補「略過」；第一頁偵測 liu.cin 狀態
- **設計 token** — hint 14→13、sectionSpacing 24；手冊偏好章引導三頁→四頁（對齊 code）

- **`yabomish.sh` 非互動 CLI** — `build [full|lite|min]`／`install`／`uninstall [--yes]`／`test` 子命令，取代 `printf '2\n1\n' |` 餵選單的 hack；`all_platforms.sh` 已切換
- **Intel 相容** — `yabomish.sh`／`run_tests.sh` 的 `-target arm64-…` 改 `$(uname -m)`；`release.sh` 上 universal binary（`swiftc_universal` helper：雙 arch 編譯＋`lipo -create`），`YABOMISH_ARCH=arm64|x86_64` 可只編單架構
- **原子安裝** — `cp → .new` → `mv 舊版 → .old` → `mv .new 進位` → 清 `.old`，失敗不再留「沒有輸入法」空窗
- **fetch_corpus 強化** — 逐檔檢查（不再「有任一 .bin 就跳下載」）；unzip 到 staging 再只搬預期檔案（壞 zip 不覆寫 Info.plist/manifest）；`curl -C -` 續傳
- **選單韌性** — `read … || break` 處理 EOF；`menu_run` 子殼層包住動作，步驟失敗回選單不關腳本；`&&` 串接保證建置失敗不裝半套
- **其他** — VER 守衛在 `rm -rf` 前；`T` 測試選項；uninstall 補使用者層級副本＋`killall YabomishPrefs`；本地 `codesign -s -`；`check_xcode` 只在需要時；`sudo -v` 預取；shellcheck 清零

## [0.3.64] — 2026-09-10

### 新功能

- **全新圖示（摺紙蝦）＋狀態列簡化** — App 圖示改為摺紙風格的捲曲蝦（macOS／iOS 同款，FLUX 生成）；狀態列圖示改為**官方風格徽章**（黑底圓角＋鏤空「蝦」的 template image，自動適配深淺選單列，規格比照 Apple 內建輸入法）；切換顯示收斂為 **Yabo（預設）／Yabomish** 二擇（移除繁中／🦐，舊值自動遷移），名稱顯示於輸入法清單。**蝦頭方向功能移除**（狀態列改文字顯示後無作用；含設定頁區塊、IconApply、偏好鍵）。注意：名稱變更需重新安裝或移除重加輸入法才會刷新 TIS 快取

- **聯想預先反白可開啟，預設關閉**（`docs/audits/20260909-suggest-preselect-option.md`）— 接續 0.3.63「Enter 不再代選第一個聯想詞」：剩下的「聯想列第 0 候選預先反白」做成開關，**預設關閉**——升級後純聯想顯示不再反白任何候選，數字鍵仍可直接選詞、方向鍵從第一個候選開始導航；偏好舊觀感者可在設定開啟。僅影響純聯想顯示（組字已空）；組字候選一律反白第一個。設定→輸入功能頁「聯想輸入」旁新卡片
- **Shift＋數字鍵輸出選項**（`docs/audits/20260908-shift-digit-option.md`）— 候選／聯想顯示中按住 Shift 再按數字列的輸出可選：「符號 !@#$%」（預設，全系統慣例）或「數字 12345」（原行為，聯想中快速插數字的出口）。設定→輸入功能頁兩卡單選。idle 狀態恆為符號；行為與 iOS 版對齊

### 修正

- **字級聯想條件字元取 `.first` → `.last`** — `BigramSuggest.suggest` 原以條件字串的首字元查表，多字送出（詞／snippet）時會接錯上文（例如送出「很好」後以「很」而非「好」預測下一字）；改取尾字，與 iOS 版對齊
- **網路版語料下載完成後即時生效** — `DataDownloader.ensureData` 原本只下載解壓，沒有任何重載路徑：`WikiCorpus`／`BigramSuggest` 為 singleton、僅在 init 讀檔，首次下載完成后聯想要等輸入法行程重啟才會活。現補上重載鏈（`WikiCorpus.reload()`＋`BigramSuggest.reload()`→`SuggestionEngine.reloadCorpus()`→`InputEngine.reloadSuggestionCorpus()`，於引擎鎖內執行避免與查詢競態），並在下載開始／完成時顯示提示（「下載聯想語料中…」／「聯想語料就緒」）、防重複下載（activateServer 每次切換視窗都會觸發）。失敗維持靜默記錄，下次啟用自動重試
- **純聯想顯示時空白鍵不收提示** — v0.3.63 起 Enter 會收掉聯想提示並把換行還給 app，但空白鍵輸出空白後提示窗仍滯留。現比照 Enter：輸出空白並收掉提示。注音／拼音反查等組字路徑不受影響
- **極簡版偏好設定無法編譯** — 未發行的 Shift＋數字鍵區塊引用 `#if !MINIMAL` 下的 `shiftDigitOutput`，`-DMINIMAL` 建置直接編譯失敗；區塊與卡片 helper 補上編譯旗標
- **組字中 Shift+8 萬用碼被攔截** — shift 區塊內數字分支排在萬用碼分支之前，組字中（候選非空）按 Shift+8 會變成「送出第一候選＋插入字面 8」，萬用碼幾乎不可達；現萬用碼分支移至最前，一律生效
- **行為自相矛盾消除** — 原「有候選時 Shift+數字→數字、idle 時→符號」改為「有候選→依偏好、idle→恆符號」
- **macOS 26 安裝崩潰（imklaunchagent Launch Constraint Violation）** — `yabomish.sh`／`release.sh` 直接執行 `imklaunchagent` 註冊輸入法，macOS 26+ 以 Launch Constraint 擋掉 shell 啟動（`EXC_CRASH SIGKILL "Code Signature Invalid"`，每次安裝產生一份 crash report）。改用 `killall TextInputMenuAgent` 迫使系統重新掃描輸入方式；`open` 與手動加入指示不變
- **DMG／PKG 安裝後簽章失效** — `root_install.sh`／`postinstall` 在複製已簽署 bundle 後用 PlistBuddy 改寫 `Info.plist`（CFBundleName／DisplayName），`codesign --verify --strict` 回 `invalid Info.plist`。`switchDisplay` 已由 `InputEngine` 在執行期讀取 UserDefaults（非 Info.plist），改寫為多餘；`iconDirection` 無任何 Swift 寫入（死偏好），icon 置換為死碼。移除全部四處 mutation 站點
- `install_prefs`／`do_uninstall` 缺 `sudo` — `/Applications/YabomishPrefs.app` 因前次 sudo 安裝為 root 所有權，無權限 `cp`／`rm`；補 `sudo rm -rf`＋`sudo cp -R`＋`sudo chmod`
- **設定程式在 Ghostty 等 GPU 終端叫不出來** — 輸入法為背景行程（`LSUIElement`），從 `NSWorkspace.openApplication` 或 `NSRunningApplication.activate()` 前景化 Prefs app 在某些 client app（如 Ghostty）下被擋住。修正：(1) 新增 `,,P` 命令直接從輸入法行程跑 `open` 啟動設定程式，不依賴 client app 的 IMK menu 支援；(2) `openPrefs()` 改用 `Process` + `/usr/bin/open` 走 LaunchServices；(3) Prefs app 加 `NSApp.activate(ignoringOtherApps: true)`、`applicationShouldHandleReopen` 重建窗口；關窗不退出（`applicationShouldTerminateAfterLastWindowClosed` → `false`）

### 改進

- **手冊與 README 全面修訂**（`docs/audits/20260910-manual-review.md`）— 雙子代理逐章對照程式碼審計後修訂：iOS 章移除已刪的跨裝置同步／Hermes 並補新功能現況；安裝章／README 改為 DMG 兩包制為主；修正 yabomish.sh 選項號（更新 4→1、移除 6→5）與「移除不刪使用者資料」錯述；`~/Library/YabomishIM/` 舊路徑全改為 `Application Support/Yabomish/`；刪 `user_phrases.txt` 與「注音反查」開關（均已不存在）；`Shift+Tab` 上一頁、日文 toast「仮」、虛詞清單、自動送字條件等描述對齊程式碼；命令表補 `,,LH/,,RH/,,SG/,,V 系列/,,X 系列`；偏好章補查字歷史 GUI、Emoji 第四卡、外觀三態；「36 部專業詞典」口徑統一為 28（36 為 terms bin 檔數，含 8 個一般詞庫）
- **發佈改為兩包制：「精簡」與「全量」，各為可雙擊安裝的 DMG（2.8MB），訊息繁／簡／英三語** —
  `tools/release.sh`（`lite` 預設／`full`）產出 **Yabomish-精簡.dmg** 與 **Yabomish-全量.dmg**：包名即選項，雙擊「安裝 Yabomish.app」→ 管理員授權 → 自動安裝輸入法到 `/Library/Input Methods`、偏好設定到 `/Applications` → 佈署使用者層資源並寫入語料等級偏好（`corpusVariant=lite/full`）→ 重啟輸入法 → **自動開啟系統設定的輸入方式列表**（`?InputSources` 深連結，實測可跳過上層頁面直接按 +）。安裝訊息依系統語言顯示繁中／簡中／英文。
  差異只在首次打字的自動下載（SHA-256 驗證，存於 `~/Library/Application Support/Yabomish/`，`WikiCorpus.resolvePath` 優先讀取故下載後即生效）：**精簡**＝基礎語料（約 15MB）；**全量**＝全量語料＋28 部專業詞典＋一般詞庫（約 100MB）。離線時打字、查碼、繁簡轉換不受影響。
  語料 zip 已備於 `build/`（`yabomish-corpus-{lite,full}-0.3.64.zip`，雜湊見 `build/corpus-hashes.txt`），Release 上傳後以 `tools/make_corpus_manifest.py --tag vX --sha256 <lite> --full-sha256 <full>` 重產清單；manifest 未含 full 段時「全量」自動降級下載基礎語料。極簡版退出預設發佈（`yabomish.sh` 仍可安裝）。
  **Yabomish-精簡.pkg／全量.pkg 為選配**：需 Developer ID Installer 憑證（存在時自動偵測並簽署，`WITH_PKG=1` 強制產出未簽署測試版）；notarytool 公證流程涵蓋 DMG 與 pkg
- **Emoji 聯想可調整與關閉** — 設定程式「聯想與詞庫」頁的聯想層順序新增第四張「Emoji 聯想」卡片（原為硬編碼固定排最前且無法關閉）：拖到最前維持既有行為、移到其他位置則文字聯想優先（聯想列 10 格有空位才顯示 Emoji）、點擊卡片完全關閉。此偏好為全域設定，不隨語境設定檔切換；MINIMAL 版與極簡安裝（無 emoji 字元對照表）不受影響


## [0.3.63] — 2026-09-07

### 修正

- **Enter 不再代選第一個聯想詞** — 純聯想顯示（組字已空）時按 Enter，原行為會送出高亮的候選詞；現收掉提示並把換行原樣還給 app（選詞請用數字鍵，Escape 收提示）。VRSF 快選等需要組字的路徑不受影響
- **設定程式「聯想與詞庫」頁版面重疊** — 聯想層順序／詞庫網格以 GeometryReader 包裹，在 ScrollView 內框架塌陷導致區塊互疊（拖放功能引入的舊疾）；量測改掛 background，拖放排序行為不變

### 新功能

- **剪貼簿還原** — `,,V` 系列貼上後 0.55 秒自動還原使用者原剪貼簿（期間有複製動作則不覆寫），不再永久破壞剪貼內容
- **蝦頭方向即時換圖** — 偏好設定的蝦頭方向原為安裝時一次性設定；現選擇時經管理者授權即時更換輸入法圖示並重啟輸入法，取消授權自動回復

### 改進

- **語料下載 manifest 化** — 下載網址與 SHA-256 移出 Swift 硬編碼，改由 `corpus_manifest.json` 驅動；新增 `tools/make_corpus_manifest.py`，日後更新語料不必改程式碼
- **DebugLog 惰性求值** — 除錯關閉時熱路徑日誌字串零成本；寫入加鎖
- **退回顯示模式可點選** — 不相容 app 的 fallbackFixed 模式接上候選字點擊命中
- **文件整併** — 設計文件與盤點報告分別歸入 `docs/design`／`docs/audits`
- **誌謝與資料來源加註** — README 補齊全部詞庫來源與授權（拼音對照、萌典詞組、NER、日本熟語、晶晶體、中式流行語），新增誌謝段落與嘸蝦米字表自備聲明


## [0.3.62] — 2026-09-07

### 新功能

- **介面外觀三態切換** — YabomishPrefs「外觀」頁新增自動（跟隨系統）／淺色／深色選項：候選字窗（游標＋固定模式）、切入提示與字根提示即時套用所選外觀，不必重登輸入法；偏好設定視窗本身同步切換方便預覽。預設「自動」，既有使用者行為不變；舊版偏好遷移已涵蓋 `appearanceMode` key
- **`,,RL 重載字表** — 說明文字自始宣稱的指令本輪才真正實作（原本回「未知命令」），與偏好設定存檔／匯入後的 `reloadTables` 通知執行同一組重載（字表＋自訂指令＋snippets）

### 修正

- **固定模式滑鼠點擊命中測試** — 原本點擊任何候選位置都送出第 1 個字；現以逐段寬度量測建立命中矩形，未命中不送字，文字被截斷（85% 螢幕寬上限）時停用點擊選字
- **字頻資料寫入檔案與同步** — 每個輸入 session 原本各建獨立 FreqTracker，flush 對象錯置：未滿批次的字頻可能永不寫入、freq.json 跨裝置同步在 macOS 永不執行；改為共用實例＋啟動時背景 deferredMerge
- **匯入新字表立即生效** — 匯入後清除的快取檔寫錯對象（`liu.cin.cache` 不存在），且 `liu.bin` 無新鮮度檢查，二次匯入永遠載舊表還回報成功；現以 mtime 檢查自動重編，匯入改走正規路徑（`~/Library/Application Support/Yabomish/`）＋`%chardef` 內容驗證＋原子替換
- **CINTable 併發安全** — 主執行緒查表與背景預熱／重載共用狀態無鎖（可能 crash）；全面加鎖，編譯移至鎖外避免重載期間打字凍結
- **emoji 候選字刪除錯位** — IMK 範圍改以 UTF-16 長度計算，非 BMP 字元不再刪除半個 surrogate pair
- **偏好變更不再卡打字** — prefsChanged 廣播去抖 0.5 秒＋重載改背景執行；啟動不再同步全量載入語料；注音表加入背景預熱並上鎖
- **YabomishPrefs** — 查字歷史顯示「,，」全形逗號錯字（照打無效）；快捷碼 CSV 匯出補欄位跳脫（含逗號／引號／換行）與 BOM；說明文件 `';`／`,,ZH` 不一致（查證 `,,ZH` 為唯一入口）全部對齊；`UserDefaults` suite 強制解包移除
- **建置版本號** — CHANGELOG 頂端為 `[Unreleased]` 時產出字面 "Unreleased" 版本字串；改取最新語意化版本

### 重構

- **repo 瘦身：大型資料檔遷移 Git LFS** — 歷史中的 `.bin`（911MB）／`.csv`／`.ods`／`.tsv`／`.parquet` 共約 1.1GB 以 `lfs migrate import --everything` 全歷史改寫（343 commits），新 clone 僅取現役資料。⚠️ 歷史 hash 全變，其他機器需重新 clone；遷移前備份 bundle 保留於 `/tmp/yabomish-pre-lfs-backup.bundle`
- **偏好快照** — 熱路徑每擊鍵 6–10 次 UserDefaults 讀取改為內部快照（NSLock 保護、setter 即時刷新、跨程 prefsChanged 通知同步），打字手感更穩
- **YabomishPrefs 卡片元件統一** — 7–8 份近乎相同的選擇卡片抽成共用 `SelectableCardView`（視覺逐欄位等價），順帶補齊聯想頁卡片的無障礙標籤；CSV 跳脫抽成共用 `csvEscape()`；查字歷史 DateFormatter 改 static 快取
- **輸入法去重** — toast 建視窗×2、候選導航×3、「送首選或跳離」×4、候選索引反查×7、拼音聲調×2 各合併為單一實作（行為逐項保持；行為已分歧的死版 `selectCandidate` 隨死碼刪除）
- **死碼清理（−500+ 行）** — 刪除 `PhraseLookup`（省 SQLite 常駐快取）、`UserPhrases`、`DomainMerger` 整檔與 `htmlToMarkdown` 等零引用程式碼；引擎死 API（`undoLastLetter`／`selectByDigit` 等）；「注音反查」「新引擎」等無效開關與對應死偏好屬性；README／測試腳本過期條目

### 行為變更

- **切換視窗時丟棄組字** — `deactivateServer` 不再代送第一候選字：使用者切換視窗／app 時，未經確認的組字一律丟棄（macOS 內建注音等多數 IM 慣例），不再憑空落入底文
- **實驗分支 `experiment/async-suggest`** — 聯想查詢移出主執行緒（可注入 executor＋世代防護），附帶為 WikiCorpus 補上完全缺失的併發鎖（lazy init 背景載入與主執行緒 reloadDomains 的既有競態）；**未定案合併**，待真實打字評估

### 移除

- **打字練習 YabomishPractice** — 已拆分至獨立倉庫 `yabomish_cahiers`（打字練習程式自成一體）；`yabomish.sh` 選單 6 同步移除。執行期資料（liu.bin／char_freq.json／freq.db、profiles 結構、UserDefaults key）完全相容，舊練習記錄在新倉庫版直接沿用

## [0.3.61] — 2026-08-25

### 新功能
- **查字歷史** — 注音反查（`,,ZH`）、同音字（`,,TO`）、拼音查碼（`,,PYS`／`,,PYT`）選字送出時自動記錄至 freq.db（`lookup_history` 表，上限 1000 筆）——這份清單就是「不會拆碼的字」。`,,LH` 檢視最近 20 筆（`字 碼 ←查詢`），`,,RH` 清除；`,,RS` 重置字頻不影響查字歷史。記錄隨 freq.json 一起走既有同步通道（macOS syncFolder／iOS iCloud，五元組去重單調合併）。MINIMAL 模式照常可用。設計細節見 `doc/20260825-lookup-history.md`
- **查字歷史 GUI** — YabomishPrefs「輸入」頁新增查字歷史區塊：檢視全部反查選字記錄（新→舊，含模式與時間）、匯出 CSV（UTF-8 BOM，Excel 直接開啟不亂碼）、一鍵清除。直接唯讀 freq.db，與輸入法即時一致
- **打字練習 YabomishPractice.app** — 獨立看打練習程式（`yabomish.sh` 選單 6）：常用字／一二碼字／弱點字／隨機字四種題源、10/20/50 字一輪或自訂文章；**空白鍵即打即送**（Enter 亦可）、免點擊自動聚焦；結算顯示每分鐘字數與準確率、成績歷程記錄。題目由使用者自備拆碼表＋公共語料字頻即時生成，弱點字直接取自查字歷史與練習錯字；不連網、不隨附任何表格資料

格式基於 [Keep a Changelog](https://keepachangelog.com/)。

## [0.3.60] — 2026-08-18

### 修正
- **徹底移除單碼空白防搶送 guard** — 先前版本在可延伸單碼按空白時跳出「再按空白確認」提示，造成輸出中斷；guard v2 信任名單僅存記憶體、程序重啟即歸零，等於每個 session 重複干擾。現已完全移除：空白一律直接送出第一候選，測試同步改為直接送出合約（87/87 passed）

### 新功能
- **「切換顯示」選項** — 偏好設定新增狀態列／輸入法名稱顯示切換（繁中 / Yabomish / 🦐），安裝時寫入 Info.plist 的 CFBundleName

## [0.3.59] — 2026-08-16

### 新功能
- **極簡安裝模式** — `./yabomish.sh` 新增第三種安裝模式：以 `-DMINIMAL` 編譯旗標將聯想與詞庫整組移除，輸入法縮至約 2MB；保留打字、注音／拼音／同音字查碼、繁簡轉換、字頻學習與 `,,PIN` 固定排序、擴充表、快捷碼（#13，@plateaukao）
- **游標跟隨橫向模式** — 游標跟隨選字窗可切換為水平排列（設定程式 → 外觀），方向鍵自動適配：←→ 移動候選、↑↓ 翻頁（#7）

### 修正
- **選字窗寬度自動縮放** — 游標模式下隱藏中的固定模式標籤殘留 Auto Layout constraint，把視窗寬度撐在舊尺寸；改為切換佈局時停用／啟用該組 constraint，寬度隨候選字數縮放（#12，@plateaukao）
- **停止追蹤二進位字典檔** — 44 個 `YabomishIM/Resources/*.bin` 與 `wiki_ner_entities.parquet`（約 170MB）自 git 索引移除，repo 不再隨字典重建膨脹。注意：既有 clone 在 pull 後工作目錄的字典檔會被移除，請先備份或重新產生（#11，@plateaukao）

### 改進
- `LSMinimumSystemVersion` 明定 14.0
- 新增 `tools/release.sh`：Developer ID 簽章 + dmg 打包（notarization 需另行提供憑證）
- 修復 `run_tests.sh` 先前無法編譯的問題（測試 stub 重複定義、缺 `engineDidShowCodeHint`），全套 80 tests passed

## [0.3.58] — 2026-07-30

### 新功能
- **同音字模式自動退出** — 新增 `homophoneAutoExit` 偏好設定（預設關閉）。開啟後，同音字查詢選字送出即自動退出同音字模式，符合傳統嘸蝦米「同音字」使用習慣
- **版本號顯示** — Yabomish 設定程式的「關於」頁與標準 About panel 皆顯示版本號，回報問題時可直接取用

### 改進
- **版本來源統一** — `build_im` 與 `build_prefs` 皆以 `CHANGELOG.md` 首行版本為單一來源，同時寫入 `CFBundleShortVersionString` 與 `CFBundleVersion`

### 文件
- **同步使用手冊與使用說明** — 補充 `同音字自動退出`、`Debug 模式` 說明，修正資料路徑為 `~/Library/Application Support/Yabomish/`，並說明舊版 `~/Library/YabomishIM/` 仍作為 `liu.cin` 匯入路徑的向後相容 fallback

### 修正
- **游標選字窗寬度不會隨候選字縮小** — 隱藏中的固定模式標籤殘留 Auto Layout constraint 與舊文字，把視窗寬度撐在舊尺寸；改為切換佈局時停用／啟用該組 constraint，選字窗寬度隨候選字數自動縮放

---

## [0.3.57] — 2026-04-27

### 新功能
- **剪貼簿處理指令** — `,,V` 貼上純文字（去格式）、`,,VT` 貼上簡→繁、`,,VS` 貼上繁→簡。透過模擬 Cmd+V 實現，換行正確保留
- **自訂指令系統** — `commands.json` 外部設定檔，支援 `open`（開啟 app）和 `shell`（執行腳本）兩種類型。`,,RL` 重載時一併載入
- **截圖指令** — `,,SS`（全螢幕）、`,,WS`（當前視窗）、`,,CS`（游標框選），存桌面 + 進剪貼簿。失敗時自動引導開啟螢幕錄製權限

### 修正
- **CIN 匯入灰掉無法選取** — `.cin` 非系統認識的 UTType，`NSOpenPanel` 改為 `[.plainText, .data]`，修復啟動引導和設定程式共 4 處
- **CIN 字表路徑 fallback** — `cinPath` 加入舊路徑 `~/Library/YabomishIM/liu.cin` 的 fallback
- **NSOpenPanel 焦點問題** — 所有 `NSOpenPanel` / `NSSavePanel` 加入 `NSApp.activate`
- **同音字模式下 ,, 命令被攔截** — 逗號不再被同音字模式吃掉，`,,to` / `,,t` / `,,h` 等可正常使用
- **Esc 一鍵解除特殊模式** — 同音字、注音、拼音模式下按 Esc 即可退出，不需再打 `,,TO`
- **聯想/emoji 候選操作** — composing 為空時左右鍵可選擇候選字、Enter 可確認送出
- **首次啟動延遲** — CIN 匯入後提前編譯 code table
- **安裝流程** — 嘗試直接啟動輸入法，減少需要 logout
- **引導畫面** — 新增「登出再登入」提醒頁

### 移除
- **`,,VM` 貼上轉 Markdown** — 無實際落地場景

---

## [0.3.56] — 2026-04-25

（已合併至 0.3.57）

---
- **截圖指令範例** — `,,SS`（全螢幕）、`,,WS`（當前視窗）、`,,CS`（游標框選），存桌面 + 進剪貼簿

### 修正
- **CIN 匯入灰掉無法選取** — `.cin` 非系統認識的 UTType，`NSOpenPanel` 的 `allowedContentTypes` 改為 `[.plainText, .data]`，修復啟動引導和設定程式共 4 處
- **CIN 字表路徑 fallback** — `cinPath` 加入舊路徑 `~/Library/YabomishIM/liu.cin` 的 fallback，避免升級後找不到字表
- **NSOpenPanel 焦點問題** — 所有 `NSOpenPanel` / `NSSavePanel` 加入 `NSApp.activate(ignoringOtherApps: true)`

### 移除
- **`,,VM` 貼上轉 Markdown** — 能吃 Markdown 的 app 自己處理 HTML 貼上，不能吃的貼 Markdown 語法更亂，無實際落地場景

---

## [0.3.55] — 2026-04-20

### 新功能
- **語境預設重新設計** — 4 組預設語境：⌨️ 預設（df）、🇹🇼 台式（tw）、🇨🇳 中式（ch）、💻 科技（tc），各自搭配對應詞庫組合
- **語境重置** — `,,XRS` 或 `,,XDF` 回到預設語境（無專業詞庫）
- **語境編輯器** — 設定程式中右鍵 profile 可「編輯」（彈出 sheet 修改所有欄位）或「複製」為新 profile
- **設定程式 Cmd+Q** — 加入 App menu，支援 Cmd+Q 關閉

### 改進
- **用詞習慣移至聯想分頁** — 臺灣用詞/中式用詞從「輸入」移到「聯想與詞庫」，與語境切換放一起
- **語境切換說明** — 設定程式中加入操作提示（點擊切換、右鍵編輯、命令碼說明）
- **詞庫查詢分列顯示** — 匹配詞條改為每詞一行，不再用頓號擠在一起
- **查碼提示延長** — 注音/同音字查碼模式下拆碼提示顯示 3 秒（一般模式 1.5 秒），不再一閃而過

### 修正
- **同音字模式逗號命令** — 修正同音字模式下 `,,` 命令被擋住的問題，`,,T` 等命令可正常切回（#6 延伸）
- **語境切換整組替換** — 修正切換語境時舊詞庫未關閉的問題，現在先關全部再開 profile 指定的

---

## [0.3.54] — 2026-04-19

### 新功能
- **語境切換器** — `,,X` + 自訂碼一鍵切換輸入模式、聯想策略、詞庫組合、地區用詞。`,,XS` 儲存、`,,XI` 顯示當前語境。最多 10 組，設定程式可管理、匯入匯出
- **聯想快速開關** — `,,SG` 切換聯想系統開關

### 修正
- **Shift 清除字根** — composing 中按 Shift 會先清除已輸入字根再切英數模式（#6）
- **空白鍵清除無效碼** — 不滿四碼且查無候選時，按空白鍵清除字根而非卡住（#6）
- **快捷碼新增驗證** — 修正超過 4 碼仍顯示「可用」的問題，新增碼長上限檢查（2–4 碼）
- **快捷碼字表衝突偵測** — 修正 CIN 碼表無法載入導致所有碼都顯示「可用」的問題（magic bytes CINB→CINM、header offset 修正、新增 Application Support 路徑）
- **快捷碼匯入驗證** — 匯入時檢查碼長度（2–4 碼）與字表衝突，略過不合法的碼並顯示匯入結果摘要

---

## [0.3.52] — 2026-04-17

### 修正
- **同音字查碼讀音誤判** — 「同」查出「痛」等破音字讀音錯誤問題。改回以萌典字表為基礎（9913 字），用 wiki 語料庫頻率修正 333 個破音字的讀音排序（常用讀音排前），補入威注音獨有 372 字，合計 10285 字
- **ZhuyinLookup 排序邏輯** — 同音字查碼不再按「同音字群字頻總和」選讀音，改用 `char_to_zhuyins` 原始順序（第一個 = 最常用讀音）

### 工具
- 新增 `tools/fix_zhuyin_reading_order.py` — 合併萌典＋威注音字表、修正破音字讀音順序的工具腳本

---

## [0.3.51] — 2026-04-16

### 新功能
- **固定同碼字排序** — 新增 `,,PIN` / `,,UNPINx` 命令，指定同碼字的候選順序（如固定「手」排在「乎」前面），不受字頻 decay 影響。FreqTracker 新增 `pinned` 表，InputEngine 新增 pin mode 狀態機
- **高對比模式** — 新增 `highContrast` 偏好設定，候選字加粗＋文字陰影，方便視覺辨識
- **首次使用提示** — 匯入字表後顯示「空白鍵送字 ｜ Shift 切英文 ｜ ,,H 說明」引導訊息
- **候選字面板引導** — 新增 `showGuide()` 方法，尚未匯入字表時顯示引導訊息
- **設定程式 Edit menu** — 加入 Undo/Redo/Cut/Copy/Paste/Select All，Cmd+C/V/X/A 在文字欄位中正常運作

### 改進
- **設定程式 UI 大改版**
  - 外觀分頁：GroupBox 改為卡片式 UI（字型滑桿＋即時預覽＋功能卡片＋蝦頭方向卡片）
  - 輸入分頁：新增選字窗 demo 預覽、固定同碼字排序區塊（PinnedOrderSection）
  - 快捷碼分頁：移除 GroupBox 改用 SectionDivider＋Label 分區、新增快捷碼編輯按鈕（✎）、支援 `#` 註解行、路徑遷移至 `~/Library/Application Support/Yabomish/tables/`
  - 聯想與詞庫分頁：加入 SectionDivider 分區
- **擴充表載入改善** — CINTable 載入擴充表時跳過空行和 `#` 註解行
- **未知命令提示** — 顯示「未知命令」時建議輸入 `,,H` 查看說明
- **安裝腳本簡化** — `yabomish.sh` 不再詢問蝦頭方向和狀態列名稱（改從設定程式調整），精簡安裝說明

### 移除
- **PrefsWindow** — 刪除輸入法內建的偏好設定視窗，改為引導使用者開啟 YabomishPrefs.app
- **DomainCardView / DomainCollectionController** — 舊的 AppKit 詞庫卡片 UI 刪除，DomainOrderManager 獨立為新檔案

---

## [0.3.50] — 2026-04-15

### 新功能
- **詞庫查詢** — 快捷碼頁頂部新增查詢功能，輸入中文詞即可查看收錄於哪些詞庫，並列出實際匹配詞條，支援匯出 CSV

### 修正
- **NAER 垃圾詞條清除** — 移除「是否是退伍軍人」「想法一致太好了」等 16 筆非術語詞條
- **NAER 拆分改善** — 正確處理 (1)(2) 編號格式、半形括號、引號，長度上限 8→16 字
- **cn_slang 短詞遺失** — 修復 build_prefix min_len=4 導致 59% 短詞（牛逼、內卷、擺爛等 1840 筆）被丟棄的問題
- **WBMM bin 格式一致化** — 全部統一為 suffix 格式（prefix + value = 完整詞），消除查詢時重複拼接問題
- **路徑統一** — 所有程式碼統一使用 `~/Library/Application Support/Yabomish/`，消除三個路徑並存的問題（DebugLog、PrefsWindow、CINTable、DataDownloader、PhraseLookup）
- **`'` `;` `/` 完整直送** — composing 中按這三個鍵會先送字再直送，英文模式下也能正確輸出 `'`
- **安全輸入偵測** — 切換到密碼欄位時清除 composing 並隱藏候選字面板
- **模式互斥** — `,,ZH`、`,,TO`、`,,PYS`/`,,PYT` 進入時互相清除對方的旗標，不再可能同時啟用多個模式
- **同音字模式穩定性** — 打碼查不到字或 backspace 刪到空時不再意外退出同音字模式（只有 Escape 才退出）
- **Shift 快按保護** — composing 中快按 Shift 不再觸發中英切換
- **deactivate 清模式** — 切換 app 時正確退出注音/拼音模式
- **線程安全** — 公開存取器改用 NSRecursiveLock，delegate 回調中讀取屬性不再 data race

### 改進
- **關於頁面** — 加入 GitHub 原始碼連結，更新路徑說明和快捷鍵速查
- **`.gitignore`** — 排除 `YabomishIM/Resources/*.bin`（94MB 語料不再追蹤）

---

## [0.3.49] — 2026-04-14

### 變更
- **`'` `;` 空閒直送** — 不再攔截單引號和分號，直接傳給 App。寫程式時 SQL 字串、JavaScript 引號、shell script 等場景不再被輸入法干擾
- **頓號回歸 `vv`** — 移除 `,,D` 命令，頓號「、」直接用嘸蝦米碼 `vv` + 空白鍵（5.7 版起的標準做法）
- **注音查碼只留 `,,ZH`** — 移除 `';` 快捷鍵切換注音模式
- **同音字模式簡化** — `,,TO` 進入後直接打碼，不再需要 `'` 前綴

### 修正
- **移除腳本路徑修正** — `yabomish.sh` 的 `USER_DIR` 改為 `~/Library/Application Support/Yabomish`（與 Swift 程式一致），移除時不再殘留字表和字頻資料
- **安裝覆蓋問題** — 安裝前先刪除舊 app，避免完整版→精簡版切換時殘留 `terms_*.bin`
- **字表偵測** — 安裝後同時檢查 `liu.cin` 和 `liu.bin`

---

## [0.3.48] — 2026-04-14

### 新增
- **精簡安裝模式** — `yabomish.sh` 選項 2，不含聯想語料（~3MB），適合只需要基本嘸蝦米輸入的使用者

### 移除
- `trigram_suggest.json`（5.4MB）、`bigram_suggest.json`（0.3MB）— 死檔，程式碼未引用
- `yabomish_data/korean/kengdic.tsv`（11MB）、`yabomish_data/kautian/kautian.ods`（4MB）— 重複的原始語料

---

## [0.3.47] — 2026-04-14

### 新增
- **NAER 語料補齊** — 從 parquet 直接建 bin，覆蓋率 84% → 99.5%（+293K 詞條，217 個子分類全部對應）
- **NAER domain 拆分** — 專業詞典 23 → 28 個：`eng` 拆為土木水利/航太/核能/紡織食品，`bio` 拆為動物生態/植物/魚類
- **專業詞典 badge** — 設定程式「聯想與詞庫」頁，專業詞典收合時顯示已啟用數量（如 3/28）
- **擴充表修正碼優先** — 擴充表（`tables/*.txt`）的字排在主表前面，可用於修正碼表錯誤

### 改進
- **NAER 詞條清洗** — 分號/逗號拆分多義詞、去括號注釋（全形/半形/方括號/黑括號）、去英文、詞長限 3-8 字
- **中國流行語清洗** — 移除 72 筆模板句（xx/XX）、解釋性文字、格式錯誤（3,119 → 3,047）
- **bin 總大小** — 185MB → 74MB（清洗 + 拆分後）

### 修正
- **clone URL** — README、usage.md、安裝手冊改為正確的 GitHub URL
- **.gitignore** — 修正 gen_pinyin_data.py/vChewing-macOS 黏在一行的 bug
- **git 歷史清理** — filter-repo 移除已刪除大檔，.git 6.5GB → 226MB

### 變更
- 移除 git tracking：YabomishPrefs.app 建置產物、data/ 殘留檔案、大 parquet、學術論文 PDF
- 專業詞典數量：×20 → ×28（README、HelpTab、手冊同步更新）

---

## [0.3.44] — 2026-04-14

### 新增
- **快捷碼管理** — 設定程式新增「快捷碼」分頁，空碼綁定自訂文字／指令（agent prompt、簽名檔等），支援匯入匯出
- **匯入字表** — 設定程式「輸入」頁頂部新增匯入按鈕，附使用說明
- **專業詞典分類** — 5 大類標題（商業醫學/人文社科/資訊工程/自然科學/地理軍事）
- **語料來源與授權** — 「關於」頁底部列出所有資料來源與授權

### 改進
- **設定程式 UI 統一化** — 新增 Typo.swift design tokens（14 字體 + 9 色彩），全域一致
- **字體大小提升** — 最小字從 10pt → 11pt，正文統一 13pt
- **視窗加寬** — 580×480 → 640×520，5 個 tab 不再擠
- **分頁合併** — 「使用方法」+「說明」+「語料授權」合為「關於」頁

### 移除
- **近似義功能** — 移除 terms_semantic.bin（29MB）、雙排候選窗、Shift+數字替換、build_semantic.py
- **emoji.txt 部署** — 改用 emoji_char_map.json 聯想，maxCodeLength 回到 4（恢復滿碼自動送字）

### 修正
- **Chrome 網址列游標跟隨** — 改用 `attributes(forCharacterIndex:lineHeightRectangle:)` 取代 `firstRect`（參考 OpenVanilla，感謝 @tzyyung 回報）
- **安裝腳本亂碼** — 蝦頭方向/狀態列名稱提示改為純文字，修正終端機顯示問題

### 變更
- 設定程式更名：「Yabomish 偏好設定」→「Yabomish 設定」
- `'` 鍵回歸官方行為：空閒時輸出頓號「、」（同音字改用 `,,TO` 命令）
- 新聞詞頻來源更正為「國家教育研究院 新聞語料庫」

---

## [0.3.43] — 2026-04-13

### 新增
- **語料大擴充** — 一般詞庫從 6 個增至 13 個
  - 歇後語 14,032 筆（chinese-xinhua, MIT）
  - 台灣俗諺 428 筆（教育部閩南語辭典）
  - 客語辭典 19,570 筆（教育部六腔：四縣/海陸/大埔/饒平/詔安/南四縣）
  - 韓語漢字詞 33,414 筆（Kengdic, MPL 2.0）
  - 台灣地名 519 筆（教育部本土語言地名, CC-BY 3.0 TW）
  - 台語學科 4,553 筆（教育部台語學科, CC-BY 3.0 TW）
  - 晶晶體 188 筆（自建，獨立 poolJJ，單字觸發）
- **兩岸用詞切換** — 偏好設定新增紫色卡片，82K 詞兩岸標記，runtime 降權
- **管理程式（YabomishPrefs.app）** — 獨立 SwiftUI 偏好設定 App
  - 五分頁：輸入、聯想與詞庫、外觀、使用方法、說明
  - 首次使用三頁引導（匯入字表 → 加入輸入方式 → 常用快捷鍵）
  - 詞庫卡片拖拉排序、啟用／停用
  - 專業詞典顯示詞數
- **三層聯想輸入** — 詞級語料（萌典/維基/新聞）→ 詞庫 → 字級（bigram/trigram）
- **yabomish_data/** — 明碼語料目錄，16 子目錄各附 SOURCE.md（來源、授權、格式、build 指令）
- **學術論文收錄** — doct/papers/（Stupid Backoff、Smoothing、MoE 等）

### 改進
- **FreqTracker: stupid backoff + 歸一化** — 取代 raw count 加權，bigram 命中用機率，未命中 fallback unigram × 0.4
- **FreqTracker: 批次緩衝寫入** — 每 50 筆 flush 一次 SQLite（BEGIN/COMMIT），I/O 減少約 50 倍
- **FreqTracker: 自適應 stupid backoff** — alpha 值從硬編碼 0.4 改為根據 session 內 bigram 命中率自動調整（前 100 次查詢用 0.4 暖機，之後用實際 miss rate）
- **word_ngram.bin 清洗** — 移除 46% 垃圾 key（英文/數字/wiki markup），7.4MB → 2.8MB
- **terms_*.bin 重建** — 純 NAER + 維基 freq≥10 過濾，砍掉 90-99% 冷門實體
- **所有 domain bin 最短 prefix 改為 2 字** — 排除單字觸發噪音（晶晶體保留單字觸發）
- **CIN 檔案大小限制** — 100MB + 500K 行，防止惡意/損壞檔案耗盡記憶體
- **關鍵路徑錯誤處理** — WikiCorpus/BigramSuggest/DomainMerger/ZhuyinLookup 的 try? 改 do/catch + DebugLog

### UI
- **對比度修正** — 亮色/暗色模式候選字窗可讀性改善
- **專業詞典兩欄 chip 佈局** — 節省空間
- **地區用詞切換** — 紫色卡片，「臺灣正體」/「简体中文」
- **說明 tab** — 快捷鍵速查表
- **新引擎 toggle 藏入 debug mode**
- **預設排序重排** — 一般詞庫/專業詞典按使用頻率重排

### 變更
- 字頻儲存從 JSON 遷移至 SQLite WAL
- 偏好設定 UI 從 AppKit 重構為 SwiftUI 獨立 App
- deactivateServer 時自動 flushAll() 確保字頻不遺失

---

## [0.2.17] — 2026-03-31

### 修正
- 全螢幕 App（cmux / Ghostty 等）中候選字窗不顯示：`collectionBehavior` 加入 `.fullScreenAuxiliary`

---

## [0.2.16] — 2026-03-31

### 修正
- 多螢幕環境下固定候選字窗跑到錯誤螢幕
- `activeScreen` 改為優先用滑鼠位置判斷所在螢幕
- CGWindowList fallback 改為找 frontmost app 面積最大的視窗

---

## [0.2.15] — 2026-03-26

### 修正
- 同音字查詢混入不相關字（查「社」出現「色」「庫」）
- 根本原因：萌典收錄所有讀音不分常用罕用
- 改用[威注音 VanguardLexicon](https://atomgit.com/vChewing/vChewing-VanguardLexicon)字表重建 `zhuyin_data.json`
- 多音字預設只顯示最常用讀音（可透過 `homophoneMultiReading` 開啟）

---

## [0.2.14] — 2026-03-24

### 修正
- 同音字 step 2 打碼後空白鍵送字失效

---

## [0.2.13] — 2026-03-24

### 新增
- 拼音查碼模式：`,,PYS`（簡體字＋簡體碼）/ `,,PYT`（繁體字＋繁體碼）
- 輸入拼音字母 + 聲調數字 1-5（空白鍵 = 一聲）查碼
- 支援 `v` → `ü` 轉換

### 修正
- 游標跟隨模式：選字窗左邊界溢出修正

---

## [0.2.12] — 2026-03-23

### 修正
- 游標跟隨模式：改善 `hasCursor` 判斷，加入視窗高度檢查與螢幕範圍驗證
- `install.sh`：修正 `defaults read` 回傳值含尾隨空白

---

## [0.2.11] — 2026-03-17

### 修正
- 滿碼自動送字：關閉偏好設定時仍會在碼長溢出時自動送字
- 擴充表解析：支援空格分隔（原本只支援 tab 分隔）

### 變更
- 程式碼重新命名：`sameSound` → `homophone`

---

## [0.2.10] — 2026-03-17

### 新增
- 擴充表系統：`~/Library/YabomishIM/tables/*.txt` 放入 tab-separated 檔案即可擴充字表
- 支援 iCloud 同步（共用字頻同步路徑下的 `tables/` 目錄）
- 安裝時自動部署 `emoji.txt`（1,906 個 Unicode 16.0 emoji，`em` 開頭五碼）
- `,,RL` 命令：重載字表 + 擴充表
- 偏好設定「匯入字表」：自動判斷 `.cin`（主表）/ `.txt`（擴充表）
- 偏好設定「編輯擴充表」：直接開啟 tables/ 目錄
- 候選字窗滑鼠點擊直接送字
- 空白鍵送出方向鍵選取的候選字

### 變更
- 碼長上限改為動態計算（從載入的字表自動推導）

---

## [0.2.8] — 2026-03-17

### 修正
- 注音鍵位對應修正：ㄛ/ㄨ/ㄟ/ㄩ/ㄝ 五個韻母 keyCode 對應錯誤

---

## [0.2.7] — 2026-03-16

### 新增
- `,,ZH` 命令：切換注音查碼模式（同 `';`）
- `,,TO` 命令：進入同音字查詢模式

### 修正
- 先按 `'` 再打碼的同音字流程無法正確查表

---

## [0.2.6] — 2026-03-15

### 新增
- 全型空格：`,,` + Space 或 Shift+Space 送出全型空格（U+3000）
- 字頻同步：偏好設定可指定同步資料夾（如 iCloud Drive），跨機共享字頻學習資料

### 修正
- 偏好設定視窗前景化

### 變更
- 偏好設定 UI 分組：選字窗、輸入、外觀、資料、除錯

---

## [0.2.4] — 2026-03-15

### 新增
- 注音模式選字後直接送出字到輸入框（同時顯示嘸蝦米碼提示）
- Debug 模式：偏好設定可開啟，記錄操作日誌至 `~/Library/YabomishIM/debug.log`
- 匯入字表改用系統原生選檔對話框

### 修正
- 匯入字表視窗跑到背景、點擊路徑崩潰

### 變更
- App 類型從 LSBackgroundOnly 改為 LSUIElement

---

## [0.2.3] — 2026-03-14

### 修正
- 先按 `'` + 字母不觸發同音字模式
- 同音字 panel 閃一下就消失
- 同音字混合所有讀音（現只取第一個讀音，聲調區分）

### 變更
- 移除 mid-compose `'` 同音字功能
- 同音字組字區顯示注音

---

## [0.2.1] — 2026-03-14

### 新增
- 字表匯入引導：首次啟動偵測空字表 → NSOpenPanel 引導匯入 liu.cin
- 偏好設定新增「匯入字表⋯」按鈕，CINTable 支援熱重載
- 安裝時自動偵測專案根目錄的 liu.cin 並複製到 `~/Library/YabomishIM/`

### 修正
- 切入 toast 改用 `TISNotifySelectedKeyboardInputSourceChanged` 監聯
- 偏好設定「匯入字表⋯」不再因 NSOpenPanel 視窗層級衝突而崩潰

### 變更
- 移除「僅圖示」狀態列選項

---

## [0.2.0] — 2026-03-14

### 新增
- `,,` 命令系統：輸入 `,,` 進入命令模式
  - `,,T` 繁中、`,,S` 簡中、`,,SP` 速打、`,,SL` 慢打
  - `,,TS` 繁→簡、`,,ST` 簡→繁、`,,J` 日文假名
  - `,,RS` 重置字頻、`,,C` 顯示當前模式、`,,H` 命令說明
- `'` 空閒時輸出頓號「、」
- 繁簡轉換表 `t2s.json`/`s2t.json`
- CINTable 新增 `shortestCodesTable`/`longestCodesTable`
- 選字框螢幕偵測：不相容 App 自動 fallback 到固定模式
- 切入 Yabomish 時顯示當前模式 toast
- 固定模式選字框顯示當前模式小標籤
- 偏好設定新增：切入模式提示開關、蝦頭方向、狀態列名稱
- 固定模式右鍵選單新增字體大小調整
- 未知 `,,` 命令顯示 toast 提示

### 修正
- `,,SP`/`,,SL` 等長碼 bug：同一字有多個等長碼時只保留一個
- `,,S` 模式修正：只顯示字表中本身就是簡體的字
- Shift 切回中文 / 注音退出 toast 顯示當前模式
- 游標模式 fallback 改用固定模式顯示

### 變更
- 模式標籤統一：「中」→「繁中」、「簡」→「簡中」

---

## [0.1.20] — 2026-03-13

### 新增
- `/` 穿透模式：空閒時 `/` 直接送給 App
- 同音字尾綴 `'`：打碼中按 `'` 自動送出第一候選字並列出同音字
- 補碼擴充 `r`/`s`/`f`：選第 3/4/5 個候選字

### 變更
- 注音反查觸發改為 `';`（蝦米官方快捷鍵）

### 修正
- 注音鍵盤 ㄣ/ㄥ 對應修正

### 改善
- 同音字結果依萌典字頻排序

---

## [0.1.19] — 2026-03-13

### 變更
- 注音資料回退至純萌典版（9,913 字）

### 修正
- 滿碼（4 碼）無候選字時自動清除

---

## [0.1.18] — 2026-03-13

### 修正
- `[]` 改走 CIN 查表
- 萬用碼結果去重
- `deactivateServer` 清理注音模式與 command buffer 殘留狀態
- `activateServer` 完整重置所有狀態

### 改善
- 字頻每 30 秒自動存檔

---

## [0.1.17] — 2026-03-12

### 修正
- 萬用碼 `*` 被「按住 Shift 暫時英文」攔截
- 萬用碼結果無法用方向鍵翻頁
- 按 `*` 後放開 Shift 誤觸中英切換

### 改善
- 偏好設定調整字體大小後即時生效

---

## [0.1.16] — 2026-03-12

### 變更
- 注音查碼觸發改為 `/zh`（原 `,,z`）
- `/` 開頭進入 command buffer，顯示 marked text

---

## [0.1.15] — 2026-03-12

### 新增
- GUI 偏好設定視窗
- 字體大小可調：游標模式 / 固定模式 / 模式提示

### 變更
- 補碼 `v` 改為選第二候選字

### 移除
- 移除 LLM 相關程式碼

---

## [0.1.14] — 2026-03-12

### 新增
- 中英模式切換時顯示 HUD 提示
- 固定模式選字窗：螢幕底部水平列，半透明毛玻璃風格
- 補碼 `v`：當 v 無法延伸編碼時，快速送出第一候選字

### 修正
- 非數字 selKey 不再造成 crash
- 移除矛盾的 sandbox entitlements
- cursor mode 多螢幕邊界檢查改用正確螢幕

### 改善
- 字頻每 500 次自動 decay（×0.9）
- 萬用碼查詢用 prefix 預過濾
- 選字窗顯示/隱藏加入淡入淡出動畫

---

## [0.1.13] — 2026-03-11

### 新增
- 同音字查詢：送字後按 `'` 進入同音字模式
- 字頻排序加入 bigram 前後文權重（unigram 70% + bigram 30%）

### 改善
- CandidatePanel 改用 label pool 重用
- reverseTable 改為 lazy-build

### 修正
- macOS 安全輸入啟用時自動跳過按鍵處理

---

## [0.1.12] — 2026-03-11

### 修正
- AZERTY 等非 QWERTY 鍵盤佈局下，`activateServer` 強制覆蓋為 ABC 佈局

---

## [0.1.11] — 2026-03-11

### 新增
- `yabomish.sh` 管理工具（編譯、安裝、移除）

### 移除
- 移除 `benchmark.swift`

---

## [0.1.10] — 2026-03-11

初始版本。

- 純 Swift macOS 嘸蝦米輸入法
- 硬體 keyCode 對應
- CIN 字表解析 + 二進位快取
- 萬用碼 `*` 模糊查詢
- 自訂選字窗（NSVisualEffectView 毛玻璃風格）
- 字頻學習（unigram）
- 滿碼自動送字（可選）
- Shift 快按切換中英、按住暫時英文
