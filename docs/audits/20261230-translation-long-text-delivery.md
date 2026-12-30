# 翻譯／OCR 長文進度與安全交付

日期：2026-12-30
分支：`main`（baseline `92998ba`）
環境：macOS 27.3.1（26C91）、arm64、Swift 6.4.4。

## 問題

`,,TR` 與 `,,VA` 是非同步剪貼簿動作，但 Phase 1 把它們的進度／結果都交給
`showModeToast`：中央 HUD 固定 **0.6 秒**淡出，長文翻譯（上限 1500 字、timeout 30 秒）
或 OCR（cold start 約 14 秒）等待期間沒有持續回饋。完成後又無條件自動貼上，會遇到：

- 使用者已移動游標、繼續打字或切換焦點，結果貼到錯誤位置；
- 翻譯途中使用者複製了新內容，同 session 分支仍自動貼上（原本 `changeCount` 只檢查
  stale／組字中分支）；
- 翻譯完成後先顯示「已翻譯」，再模擬 Cmd+V；目標 app 若忽略貼上，HUD 仍顯示成功；
- 長文整段一次送 Translation.framework，接近 30 秒 timeout 就整個失敗，沒有分段進度。

## 調整內容

### 1. 任務狀態 HUD 與模式提示分離

`YabomishIM/Sources/HUDToastPresenter.swift`

- 新增 `.status` 槽位與 `showStatusToast(_:duration:)`；`duration == nil` 表示持續顯示直到被
  取代或 `dismissStatusToast()`。
- 模式提示仍維持 0.6 秒；翻譯／OCR 的進度為持續 HUD，完成或失敗訊息停留 3 秒
  （`ClipboardDeliveryPolicy.statusToastDuration`）。
- 狀態 HUD 沿用中央 HUD 的外觀偏好（字型、字色、描邊、透明度、視覺效果）；不覆蓋模式提示
  與拆碼提示槽位。
- controller `deactivateServer` 會收起進度 HUD，避免跨 app session 殘留。

### 2. 共用交付政策

`YabomishIM/Sources/Shared/ClipboardDeliveryPolicy.swift`

`ClipboardDeliveryPolicy.decide` 的優先序：

1. `clipboardChanged` → 不覆蓋新剪貼簿，也不自動貼上；
2. `focusChanged` → 放剪貼簿並提示焦點已切換；
3. `composing` → 放剪貼簿並提示組字中；
4. `selectionChanged` → 放剪貼簿並提示游標已變更；
5. `longText`（來源 > 200 字）→ 放剪貼簿，提示按 `,,V` 貼上；
6. `slow`（耗時 > 1 秒）→ 放剪貼簿，提示按 `,,V` 貼上；
7. 其他（短句且快速、焦點與剪貼簿未變）→ 自動貼上。

`,,TR` 與 `,,VA` 共用此政策。長文／慢速不再在使用者等待後直接改動游標位置；剪貼簿
已變更時保留使用者的新內容，僅顯示「未貼上」狀態。

### 3. 長文分段翻譯與進度

`YabomishIM/Sources/Shared/TranslationSupport.swift`

- 新增 `splitIntoChunks(_:limit:)`，預設每段 400 個 `Character`；保留 grapheme cluster，
  保證 `chunks.joined() == text`，優先於換行、句末標點、空白處切分，找不到時才硬切。
- 翻譯上限仍為 1500 字；均勻長文會切成 4 段（每段 400 字），段落邊界可能略增段數，
  但每段都不超過 400 字且串接後與原文完全一致。

`YabomishIM/Sources/Shared/SystemTranslationService.swift`

- `translate(... onProgress:)` 在同一 `TranslationSession` 內逐段翻譯，回報 `(done, total)`；
  無字母的純標點／空白段直接保留原樣，不呼叫框架。
- 總 timeout 30 秒仍涵蓋全部段落；任一有字母的段落回空結果即失敗。
- `TranslationRace` 改為攜帶 `TranslationError`，保留 `.emptyResult` 等精確錯誤。

`YabomishIM/Sources/ClipboardActionCoordinators.swift`

- 翻譯／OCR 啟動時顯示持續進度 HUD（例如「翻譯中… 繁體中文 → English（第 2/4 段）」）。
- 擷取 request 開始時的 client、選取範圍、clipboard changeCount、時間與來源長度；
  完成時交給 `ClipboardDeliveryPolicy` 決定自動貼上或剪貼簿交付。
- 所有錯誤與結果訊息改走 3 秒狀態 HUD；新的 `,,TR`／`,,VA` 請求會先收起舊進度 HUD，
  request token 仍負責丟棄被取代的結果。
- 自動貼上前仍檢查 Secure Input；貼上流程與剪貼簿還原維持原設計。

### 4. OCR 同步調整

`,,VA` 也改用持續進度 HUD 與相同交付政策：cold start 14 秒不再只有 0.6 秒提示，
長文、耗時較久或焦點／游標／組字中變更時結果放剪貼簿並提示按 `,,V` 貼上；若中途
剪貼簿已變更則保留新內容、不覆寫也不貼上。

## 文件同步

- `docs/usage.md`、`YabomishPrefs/Resources/help.md`、`site/src/content/chapters/04-modes-and-commands.md`
  更新 `,,TR`／`,,VA` 的進度、分段、長文／慢速剪貼簿交付行為。
- `tools/variant-matrix.yaml`：`system-translation`／`clipboard-image-ocr` 新增
  `Shared/ClipboardDeliveryPolicy.swift` compile unit 與 notes。
- `CHANGELOG.md` `[Unreleased]` 加入本次修正與工程驗證。

## 測試

新增 `YabomishIM/Tests/main.swift`：

- `testClipboardDeliveryPolicy`：短句快速自動貼上、clipboard 變更優先於其他原因、
  焦點／組字／選取變更、長文與慢速的 clipboard-only 決策，以及邊界值。
- `testTranslationChunking`：短字、空字、limit 0、長文、段落換行、emoji grapheme cluster、
  均勻 1500 字預設 4 段、段落邊界密集的 1500 字，以及每段 `joined()` 還原原文。

實際 Translation.framework probe（`zh-Hant → en`，790 字）：

- `chunks=2`、`maxChunk=398`、`progress=1/2,2/2`、`elapsed=10.28s`、成功輸出 3410 字。
- 391 字單段：`chunks=1`、`progress=1/1`、`elapsed=5.51s`、成功輸出 1702 字。

### 完整驗證

| 檢查 | 結果 |
|---|---|
| `./yabomish.sh test` | **897 passed, 0 failed**（CLI 22 tests OK、skill workflow 6 tests OK） |
| `./yabomish.sh build full` | 成功（`20261230.1446.92998ba`） |
| `./yabomish.sh build nano` | 成功（`20261230.1448.92998ba`） |
| `bash YabomishIM/Tests/run_panel_e2e.sh` | **35 passed, 0 failed** |
| `cd site && npm run build` | 13 pages 成功 |
| `python3 tools/gen_prefs_table.py --check` | 86 鍵同步 |
| `ruby tools/check-variant-matrix.rb` | 38 rows 無漂移 |
| `git diff --check`、`bash -n yabomish.sh tools/release.sh` | 通過 |

## 已知限制

1. 長文／慢速結果目前是「放入剪貼簿＋HUD 提示按 `,,V`」，尚未做可互動的結果預覽確認面板；
   使用者若想直接貼上仍需再按 `,,V`（或 `Cmd+V`）。
2. 若翻譯途中剪貼簿已被變更，結果會依政策捨棄而不覆寫新剪貼簿；HUD 會提示「未貼上」。
3. 分段翻譯以段落／句末優先，跨段語境與部分標點空白可能與整段一次翻譯略有差異；仍保留
   原文順序與總長度上限。
4. 短句快速自動貼上仍透過合成 Cmd+V 或 IMK fallback，無法從目標 app 取得「確實插入」的
   成功回執；若目標 app 拒絕貼上，只能靠使用者觀察。
5. 本次未改 `,,FIX`（AFM 校對）與 LLM coordinator 的既有 0.6 秒提示；後續可評估是否共用
   3 秒狀態 HUD。
