# `,,TR` 圖片 OCR fallback

日期：2026-12-30

## 背景

使用者複製圖片後輸入 `,,TR`，畫面顯示「剪貼簿為空」。原因是 `,,TR` 只讀取
`ClipboardProcessor.plainText()`；圖片剪貼簿沒有文字，而圖片 OCR 原本只存在
`,,VA` 路徑。文字與圖片同時存在時，`ClipboardTranslationCoordinator` 應維持
文字優先。

## 變更

- `TranslationSupport.clipboardTranslationInput(text:hasImage:)` 集中決定
  `,,TR` 的輸入來源：
  - 非空白文字 → `.text`
  - 沒有可用文字但有圖片 → `.image`
  - 兩者皆無 → `.empty`
- `ClipboardTranslationCoordinator` 新增 macOS 圖片 fallback：
  - `,,TR`／`,,TR<目標>` 在剪貼簿只有圖片時，先以 `ClipboardOCR`（Apple
    Vision，`zh-Hant`／`zh-Hans`／`en-US`）辨識。
  - 辨識期間 HUD 顯示「圖片文字辨識中…（完成後翻譯）」；完成後沿用既有的
    `prepareSource`（去空白、可翻譯文字檢查、1500 字上限、來源語言偵測、來源
    與目標相同檢查）與 `startTranslation`（分段進度、交付政策、剪貼簿保護）。
  - OCR 失敗、辨識文字為空、安全輸入期間、request 被新動作取代、或 OCR 期間
    剪貼簿已變更時，保留剪貼簿內容並以 3 秒狀態 HUD 提示，不覆寫也不貼上。
  - request 的 `changeCount`、`startedAt`、client、選取範圍與 session generation
    在 OCR 前捕捉；因此交付政策的 1 秒門檻包含 OCR 等待時間，長 OCR 結果不會
    在使用者等待後自動改動游標。
  - `ClipboardTranslationCoordinator` 新增可注入的
    `secureInputEnabled`（預設 `IsSecureEventInputEnabled`），僅作為測試 seam，
    正式行為不變。
- 測試：新增 `clipboardTranslationInput` 的文字優先／空白文字 fallback／圖片
  fallback／空剪貼簿案例，以及 image-only 剪貼簿沒有 plain text 的斷言。
- 文件與設定程式：README、`docs/usage.md`、`YabomishPrefs/Resources/help.md`、
  網站手冊第 4／8 章、`TranslationTab` 使用說明與 `CHANGELOG.md` 補上
  `,,TR` 圖片 fallback。

## 驗證

- 隔離 harness（實際 Apple Vision + Translation.framework，macOS 27.3 arm64）：
  - 複製含「今天天氣很好，我們一起去公園散步。」的測試圖片，呼叫
    `,,TR`（target `en`）。
  - progress：`圖片文字辨識中…（完成後翻譯）` → `翻譯中… 繁體中文 → English（17 字）`
  - 結果放入剪貼簿：`The weather is nice today, so let's go for a walk in the park together.`
  - 狀態：`翻譯完成（71 字）：已放入剪貼簿，按 Cmd+V 貼上（或 ,,V）`
  - 通過（此環境螢幕鎖定、系統 secure input 為啟用，因此 harness 以測試 seam
    關閉 secure-input gate；正式程式仍會檢查）。
- `./yabomish.sh test`：885 passed, 0 failed
- `./yabomish.sh build full`／`./yabomish.sh build nano`：成功
- `bash YabomishIM/Tests/run_panel_e2e.sh`：35 passed, 0 failed
- `ruby tools/check-variant-matrix.rb`：38 rows 無漂移
- `python3 tools/gen_prefs_table.py --check`：86 鍵同步
- `git diff --check`：通過

## 已知限制

- 只處理 `public.png`／`public.tiff`／`public.jpeg`／`public.heic` 等圖片內容；
  純檔案 URL 剪貼簿仍不視為圖片（沿用 `,,VA` 既有契約）。
- `,,TR` 本身仍要求 macOS 26+ 與已安裝的翻譯語言包；版本或語言包不足時，
  在 OCR 之前或翻譯階段顯示既有錯誤。
- 短句或混排 OCR 結果仍可能被來源語言偵測判定為 ambiguous；這與文字剪貼簿
  路徑一致。
