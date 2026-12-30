---
title: "快捷碼與擴充表"
order: 7
---

Yabomish 提供兩套自訂機制——**快捷碼**與**擴充表**，讓你把常用的文字片段、指令、簽名檔綁定到短碼上，打幾個字母就能送出整段內容。

---

## 7.1 快捷碼系統

### 什麼是快捷碼？

嘸蝦米字表中，並非所有 4 碼的組合都有對應的字。這些「空碼」可以拿來綁定你自訂的文字，稱為**快捷碼**。

打碼 → 空白鍵送出，就像打一般的字一樣，只是送出的是你預先設定的整段內容。

### 適用情境

| 用途 | 範例碼 | 送出內容 |
|------|--------|----------|
| AI agent 指令 | `agpt` | 請用繁體中文回答，並附上參考來源 |
| Prompt template | `aprm` | 請扮演資深 Swift 工程師，逐步分析以下程式碼： |
| 常用片語 | `athy` | 感謝您的來信，我會盡快回覆。 |
| 簽名檔 | `asig` | —\n王大明\n大明科技 技術長\nming@example.com |
| 程式碼片段 | `alog` | print("DEBUG: \\(#function) line \\(#line)") |

> **提示**：內容中可使用 `\n` 表示換行，送出時會自動轉為實際的換行字元。

### 管理方式

快捷碼在設定程式（YabomishPrefs.app）的「**快捷碼**」分頁中管理：

1. **新增**：輸入 4 碼的編碼與對應內容，按下「加入」。系統會自動檢查該碼是否已被字表、其他快捷碼或一鍵指令佔用，若衝突會提示你換一個碼。
2. **搜尋與刪除**：列表上方有搜尋欄，可快速找到並刪除不需要的快捷碼。
3. **匯入匯出**：支援 tab-separated 的 `.txt` 檔案，方便備份或與他人分享。匯入時會自動驗證每筆編碼是否為 4 碼，並檢查是否與字表或一鍵指令衝突，不合法的碼會被略過，匯入完成後顯示結果摘要。

匯入匯出的檔案格式為每行一筆，編碼與內容之間以 Tab 分隔：

```
agpt	請用繁體中文回答，並附上參考來源
asig	—\n王大明\n大明科技 技術長\nming@example.com
alog	print("DEBUG: \(#function) line \(#line)")
```

設定程式底部會顯示目前 **4 碼空碼的剩餘數量**，讓你知道還有多少碼可以使用。

---

## 7.2 擴充表系統

快捷碼的底層其實就是擴充表的一部分。Yabomish 的擴充表系統讓你用純文字檔擴充輸入法的內容。

### 檔案位置

```
~/Library/Application Support/Yabomish/tables/*.txt
```

此資料夾下的所有 `.txt` 檔案都會被載入。`tables/` 只載入使用者自行放置的 `.txt` 擴充表；Emoji 聯想不是擴充表，而是由語料檔 `emoji_char_map.json` 驅動（隨安裝或首次語料下載提供）。

### 檔案格式

每個擴充表都是 **tab-separated** 的純文字檔，一行一筆：

```
編碼<Tab>內容
```

例如：

```
agpt	請用繁體中文回答，並附上參考來源
asig	—\n王大明\n大明科技 技術長
xhrt	❤️
xstr	⭐
```

### 快捷碼與擴充表的關係

透過設定程式管理的快捷碼，實際上儲存在：

```
~/Library/Application Support/Yabomish/tables/user_shortcuts.txt
```

你也可以直接用文字編輯器修改這個檔案，效果完全相同。

### 即時重載

修改擴充表檔案後，不需要重新啟動輸入法。只要在輸入狀態下打：

```
,,RL + 空白鍵
```

即可即時重載所有擴充表，修改立刻生效。

---

## 7.3 多台 Mac 共用資料（進階）

設定程式「關於」頁底部有同步資料夾選擇器；如需在多台 Mac 之間共用資料，也可用 CLI 設定 `syncFolder`（指向 iCloud Drive 等同步目錄）：

```bash
python3 tools/yabomishctl.py set syncFolder <路徑> --allow-risky
```

`syncFolder` 為風險鍵，需加 `--allow-risky`；CLI 寫入前驗證、失敗 rollback，成功自動廣播 `com.yabomish.prefsChanged`。同步範圍為：

| 項目 | 說明 |
|------|------|
| `freq.json`（字頻快照） | 你的選字習慣與頻率統計 |
| `tables/` 擴充表 | 包含快捷碼在內的所有擴充表檔案 |

> 一般使用者可忽略本節——單機使用不需要任何設定。字表檔案（`liu.cin` / `liu.bin`）不在同步範圍內，每台電腦需各自匯入。

> 進階：`syncFolder` 存在 UserDefaults suite（stable 為 `com.yabomishim.inputmethod.YabomishIM`，dev／nano 各自獨立）。若不用 CLI 而直接 `defaults write`，須指定正確 variant 的 suite，且不會自動通知 IM——需重啟輸入法或自行補發 `com.yabomish.prefsChanged`。完整 90 鍵與允許值見 `docs/settings-reference.md`（機器可讀 schema：`docs/settings-schema.json`）。

---

## 7.4 自訂指令（commands.json）

除了打字展開，Yabomish 還支援「觸發即執行」的指令型自訂：打 `,,` 加短碼再按空白，可以展開文字、執行 shell、開 app，或詢問本機 AI agent。

### 設定檔位置

```
~/Library/Application Support/Yabomish/commands.json
```

macOS、iOS 共用同一份檔案格式（檔案格式相同，可手動複製共用）。iOS 鍵盤只執行 `text` 型，其餘型別在 macOS 上生效。

### 五種型別

```json
{
  "auau": { "type": "text",  "text": "sudo apt update && sudo apt upgrade" },
  "ss":   { "type": "shell", "run": "screencapture -x ~/Desktop/shot-$(date +%s).png" },
  "saf":  { "type": "open",  "app": "Safari" },
  "ask":  { "type": "hermes", "send": "幫我總結這篇", "url": "http://127.0.0.1:8765/ask" },
  "insg": { "type": "preset", "name": "IG 貼文", "prompt": "把以下改寫成 IG 貼文：\n{clip}\n要求：{input}" }
}
```

| 型別 | 行為 | 平台 |
|------|------|------|
| `text` | 展開成文字直接送出 | macOS / iOS |
| `shell` | 非同步執行 shell 指令（5 秒逾時） | 僅 macOS |
| `open` | 開啟或切換到指定 app | 僅 macOS |
| `hermes` | 把 `send` 字串 POST 到本機 agent，回覆插入游標處 | macOS（輸入法）／iOS（容器 App 內） |
| `preset` | 預設 AI prompt，key 即指令（`,,INSG`／`,,INSG〈補打〉` 直接啟用）；`,,PR` 開浮動選單瀏覽 | 僅 macOS |

輸入 `,,auau` 空白即觸發；`,,RL` 重載字表時會一併重載此檔。內建指令與模式碼優先於自訂條目；`pr`、`ai` 開頭的完整名稱若精確命中 text、shell、open、hermes 條目，該條目先執行；`x`、`unpin`、`afm`、`tr` 開頭永遠由內建處理（`afm` 為 AFM 會話語境、`tr` 為翻譯指令保留）。

### Hermes 型別與安全邊界

`hermes` 是與本機 AI agent（如 Hermes）的橋接：送出你預先寫好的 `send` 字串，把回覆直接打到游標位置。等同把 `,` 查詢」變成一個鍵。

安全設計：

- **僅允許本機位址**——`url` 只接受 `127.0.0.1`、`localhost`、`::1`，scheme 限 `http`。網域、區網 IP、HTTPS 一律拒絕，防止設定檔被竄改後外傳資料。
- **只送出 `send` 字串本身**——不送鍵擊紀錄、不送輸入內容、無任何背景流量。
- 回覆支援純文字或 `{"text"|"reply"|"response"|"content": "..."}` JSON 格式（60 秒逾時）。

### `preset` 型別與 `,,AI`

`preset` 是「一個碼綁一段 prompt 樣板」的 AI 快捷方式——key 本身就是指令：

- `,,INSG` 直接啟用該 preset；`,,INSG〈補打〉` 把碼後殘餘字代入樣板的 `{input}`。
- `,,PR` 開浮動選單瀏覽全部 preset（↑↓ 移動、1-9/0 直選、Enter 確認、Esc 取消）；`,,PR〈碼〉` 亦可前綴啟用，打不存在的碼會 toast 後自動開選單。
- 樣板 `{clip}` = 送出當下的剪貼簿全文、`{input}` = 補打內容。選中後進 `,,AI` 浮動窗，可再編輯才送出。
- 比對為**最長前綴**。保留碼（如 `zh`、`p`、`s`）不做前綴比對；以 `pr`、`ai`、`x`、`unpin`、`afm`、`tr` 開頭的 key 會被存檔擋下。觸發碼一般為 4 至 16 個小寫英文字母空碼；內建摘要 `sum` 是唯一例外（3 碼、可與字表同碼，只在 `,,` 命名空間觸發，不影響字表打字）。規則見[第 8.12 節](/yabomish/chapters/08-preferences)。
- **每個 preset 可以綁專屬 AI 來源**（設定 → AI → 一鍵指令，每列「AI 來源」下拉）：跟隨預設／Apple Intelligence（內建）／本機服務（自動偵測 Ollama `:11434`、LM Studio `:1234`；oMLX `:8000` 請用「已存端點」參照）／雲端（跟隨 API 連線設定）／已存端點／pi agent（本機）。commands.json 對應欄位為 `"ai": { "mode", "command", "baseURL", "model", "apiKey", "endpoint", "keyAccount", "url", "extra" }`，缺的欄位回落全域設定。
- 內建摘要：`,,SUM` 直接把剪貼簿文字送 AI 摘要成三行重點（預設繁體中文）；`sumtw`／`sumus`／`sumjp` 分別是繁中／English／日本語摘要範本，未匯入時仍以內建 prompt 提供，匯入後可在 AI → 一鍵指令自訂。
- 刪光一鍵指令後，設定 → AI 按「**匯入預設範本**」可救回 13 組內建範本：fany 英翻中、zhen 中翻英、jpzh 日翻中、defn 找詞釋義、wenb 文言→白話、gwen 公文書體、sum 摘要（預設）、sumtw 摘要（繁體中文）、sumus 摘要（English）、sumjp 摘要（日本語）、insg IG 貼文、thrd Threads 短文、code 看程式碼。
- **已存端點**：設定 → AI →「已存端點」可儲存常用 API 組合（名稱／Base URL／模型），存進 `ai-endpoints.json`；API key 存鑰匙圈（見下一點）；一鍵指令的「AI 來源」選「端點：〈名稱〉」即以參照使用（commands.json 寫 `"ai": {"endpoint": "名稱"}`），之後改網址或模型一次生效，不用逐列改。操作：「從服務商目錄新增…」直接長出一列端點；每列「套用為連線」原子搬移 URL/model/key（無 key 的端點會清掉預設連線的 key，避免 stale 雲端 key 外洩）；「存為端點…」把當前預設連線複製成命名端點。
- **API key 存系統鑰匙圈**：API 連線與各端點的 key 存 macOS Keychain，不寫入檔案；舊版存在 plist 的 key 會自動遷移。輸入法首次讀取時系統會問「總是允許」——那個對話是系統的信任證明。`keyAccount: "endpoint/<名稱>"` 只會在目標 Base URL 與該端點相符時使用，`default` 只會用於全域 Base URL，避免被改寫的 preset 把已存 API key 外送到其他伺服器。
- **風險提醒**：`,,AI`／一鍵指令送出的 prompt 與 `{clip}` 剪貼簿內容會經過 AI 服務商伺服器。雲端（尤其中國端點的 LLM 與服務商）有記錄與監管風險——敏感文字建議綁 Apple Intelligence 或本機自架，第三方端點自行評估後再綁定。文字場景建議平價模型（gpt-5-mini、gemini-2.5-flash、claude-haiku 級），並在服務商後台設定每月上限與 key 到期日。
- **進階參數（extra）**：API 連線的「進階參數」欄與 preset/endpoint 的 `"extra"` dict 會原樣灌進 chat.completions body——各家 effort/reasoning/thinking 欄位自行對應（OpenAI `"reasoning_effort"`、Anthropic `"thinking"`）；`model`／`messages` 保留鍵不給覆寫。
- **設定包**：AI 分頁底部可「匯出／匯入設定包」：commands.json＋ai-endpoints.json＋AI 連線存一個 JSON 備份；API key 在鑰匙圈不隨檔走，匯入後到各端點補 key 即可。匯入時若有不合規的觸發碼或與快捷碼同碼，整包不寫入，並列出最多 5 個問題鍵。

`,,AI` 本身也可單獨用：

- `,,AI` 開浮動輸入窗（可打中文），Enter 送出、Esc 取消；`,,AI〈prompt〉` 略過視窗直送。
- 後端在**設定 → AI** 分頁切換：CLI 指令樣板（預設 `fm`，30 秒逾時）或 HTTP Provider（60 秒逾時）。
- **設定精靈**：首次進 AI 分頁會自動偵測可用的 AI（Apple Intelligence／本機 Ollama、LM Studio、oMLX／雲端服務商），選一個、送一句實測即完成；之後可按「重新執行設定精靈」或「跳過，直接手動設定」。oMLX 若啟用 API key，精靈會列出需要驗證的本機端點，下一步可填 API key 與必填的模型名稱。
- 生成中按空白處理；完成時焦點仍在原位 → 送到游標，焦點已切換 → 放入剪貼簿並提示。

### 安全提醒

`shell` 型別具備任意程式碼執行能力，`hermes` 型別會發出網路請求（僅限本機）。**請勿載入來源不明的 commands.json**，只使用自己或信任者提供的設定檔。

---

## 實用技巧

- **命名慣例**：建議快捷碼以特定前綴開頭（如 `a`），避免與日常打字衝突。
- **多行內容**：善用 `\n` 換行，可以把整段簽名檔或模板塞進一個快捷碼。
- **團隊共享**：把擴充表匯出後分享給同事，大家就能用同一套快捷碼。
- **分類管理**：你可以在 `tables/` 下建立多個 `.txt` 檔案，依用途分類（如 `work.txt`、`emoji.txt`），方便管理。

---
