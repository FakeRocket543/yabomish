# 0.5.0-beta.1 文件更新報告（2026-12-17）

## 範圍

- `README.md`、`docs/usage.md`、網站 12 章（實際修改 8 章）、`Manual.astro`、`index.astro`
- 新增圖：`docs/images/candidate-cursor-thumb.png`、`site/public/images/candidate-cursor-thumb.png`（真實截圖：游標模式候選窗＋拇指提示色點）

## 主要修正

1. **版號單一來源**：網站三處硬編 `v0.4.3` 改 `v0.5.0-beta.1`；DMG 檔名改 `<版號>` 佔位，不再寫死；`Manual.astro` 章節陣列補漏第 12 章（iOS）。
2. **三版對照**：lite/full/nano 表格補上 nano 隨包設定程式 `~/Applications/YabomishNanoPrefs.app`、lite/full DMG 不含語料僅 `corpusVariant` 差異、beta zip 未公證說明。
3. **候選窗右鍵（雙模式）**：糾正「只有固定模式有右鍵」舊說；新增左鍵＝選字、右鍵＝調整分工，含對齊/透明度/字級/固定↔跟隨，對齊僅固定模式套用；觸控板 Control+點擊。
4. **AFM 英文續寫**：三處文件同步——英數模式預設不觸發、開啟後停頓且組字空才觸發、詞中不搶聯想、語言由語境尾端判定、密碼欄位不觸發。
5. **中英分色**：候選窗頁「英文候選」節（usage、ch08 分色表）：鎖定預設開、四鍵逐項覆寫。
6. **頁面歸屬糾正**：聯想輸入/預先反白在「聯想」頁（非「輸入」）、選字窗位置在「候選窗」頁（非「輸入」）、高對比在候選窗頁（非「介面」）、頁數 13 頁（非 12/五分頁）、憑空存在的「注音反查」開關與 `';` 入口刪除、詞庫數量 12+28 更正、同步資料夾 UI 仍在（AboutTab）更正 ch07 矛盾。
7. **資料路徑補齊**：`ai-endpoints.json`、`user_english_dict.json`、`user_snippets.json`、`contexts/`、`freq.json`。
8. **架構樹**：刪除不存在的 `AppearanceTab.swift`/`DomainCardView.swift`，補 `CandidateTab`/`InterfaceTab`/`DomainsTab` 與 MINIMAL 排除註記。

## E2E 驗證（實際執行）

| 驗證 | 結果 |
|---|---|
| `cd site && npm run build` | 13 頁建置通過，exit 0 |
| 新圖進 `dist/images/candidate-cursor-thumb.png` | 存在 |
| 章節內連結 `/yabomish/chapters/*` | 目標章節皆存在（03/04/05/06/07/08） |
| Markdown 表格列寬掃描 | 無斷裂列 |
| 圖片引用存在性 | 全數命中（無 missing） |
| 殘留舊字串掃描 | 「聯想與詞庫/外觀分頁/0.4.3/各約 3.1MB/臺灣正體/13 一般」皆已清除 |

## 截圖限制（誠實揭露）

- 候選窗實圖為真實截圖（dev 版 `0.5.0-beta.1-dev`、NanoE2E harness）。
- **右鍵選單合成圖未取得**：CGEvent 合成右鍵（warp/post/postToPid 三種）皆無法穩定投遞至 IMK 候選窗面板——後由使用者提供真實截圖（固定模式右鍵選單）補齊，存 `candidate-rightclick-fixed.png` 並已嵌入 ch03 與 usage。
- nano 輸入法選單、AFM 設定區段截圖未補（選單列合成點擊同樣不穩）；文字說明已齊全。

## 待辦（第二段正式版前）

1. 真人補拍：候選窗右鍵選單（游標/固定兩模式）、nano 輸入法選單、聯想頁 AFM 區段。
2. 既有 9 張 prefs webp 為舊 UI（2026-08～11），建議重拍。
3. `Manual.astro`/`index.astro` 章節陣列雙份維護，易漏同步——正式版可考量化為單一來源。

## Review 追蹤

### 第一輪（已結案）
- ReviewDocs／ReviewDocs2 長時間未交付最終清單，以主查自審結案（逐檔 diff 複核、殘留掃描、site build 13 頁、圖片/連結/表格全驗）。
- 兩路遲到回報之確定項已修（commit `b3fd498`）：MINIMAL AFM 表述改「無設定介面、自動鏈 inert」、`freq.json` 移出 Application Support 樹（僅 syncFolder）、lite/full 差異補 full 含 `terms_*.bin`、nano 缺頁補 AI 頁、usage 表格 `\>` 轉義統一、自訂詞操作更正（新增於打字時「＋前綴」）。

### 第二輪（子代理重啟，已交付兩路）
- ScoutFactFresh 事實表已交付（字級 10–30／右鍵 14–48／透明度 30–100%／拇指預設／stable 13 頁 nano 9 頁／`englishStyleLinked` 鍵名）。
- RevDocsFresh1 已交付 5 項，全部屬實並已修（commit `9882f77`）：README min prefs 描述糾正（min 仍裝 MINIMAL prefs、跳過的是語料下載）、保留前綴四處補 `afm`、usage 主選單字樣改「編譯 + 安裝」、README 示例檔名補 beta 後綴、freq.json 表下註。
- RevSiteFresh 已交付 6 項（錯誤 5／過時 1），全部屬實並已修：① ch01「full 另含 terms_*.bin」改回 corpusVariant 差異（main 流程一律 `build_im dl`，`release.sh:753`）；② ch05/ch10 詞庫頁歸屬改一般/專業詞庫頁；③ ch08 關於頁補同步資料夾設定段；④ 處理器改 Universal（`swiftc_universal` arm64+x86_64）；⑤ `,,VT/VS` 改簡↔繁轉換（`InputEngine.swift:743-753`）；⑥ 刪除不存在的蝦頭方向步驟項。主查自審另補 ch07 保留前綴 `afm` 與 ch08 列式佈局（commit `e455ac6`）。
