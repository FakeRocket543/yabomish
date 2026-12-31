# Yabomish 官網資訊密度改善報告

日期：2026-12-31  
範圍：官網首頁（yabomish.lcn.tw）資訊密度與層級調整；官網與手冊主題（light 白紙／dark Rhodia）與明暗切換維持不變。

## 摘要

依前一輪 UI/UX 建議完成資訊密度第一、二批調整：減少第一屏同時出現的訊號數量、移除重複小字標籤、縮短主文、導覽由 6 項減為 4 項、鉛字卡由 6 層標註減為 2 枚鉛字加 1 行圖說、五柱改為短標題列、常用鍵由 12 列減為 6 列、章節列表只留章號與章名，並拉開主要區塊垂直節奏。文案同步將「候選窗，按你的樣子」改為「候選窗，直的橫的任你選。」。

## 研究依據

- Nielsen Norman Group, *Minimize Cognitive Load to Maximize Usability*：避免視覺雜訊、減少重複連結與無意義的裝飾字體，降低認知負荷。https://www.nngroup.com/articles/minimize-cognitive-load
- Nielsen Norman Group, *Visual Hierarchy in UX: Definition*：以鄰近性與共同區域建立分組，讓注意力先落在主要目標。https://www.nngroup.com/articles/visual-hierarchy-ux-definition
- Yale University Usability, *Less is More*：限制每頁同時呈現的選項數量，讓決策更快。https://usability.yale.edu/ux/best-practices/less-is-more

## 本輪改善

### 第一屏與導覽
- 頂部資訊列由 3 項（版本、日期、網域）縮為 2 項（版本、GitHub 連結）；手機隱藏。
- 主導覽由 6 項（壹 特色／貳 版樣／參 檢字／肆 下載／伍 手冊／陸 討論）減為 4 項（特色／示範／下載／手冊），移除中文序號；主導覽以 `1fr auto 1fr` 真正置中。手機導覽同步 4 項並平均分布。
- 移除 hero 眉標、左側直排 rail、hero 規格 meta 列。
- hero 主文由 100 多字壓縮為 1 句（含既有五項體驗：可靠、高速、打起來流暢、中英切換簡便、高速輸入不吃字）；手機以 `white-space:nowrap` 避免「高速」被斷行拆開。
- hero 主要按鈕改為外框樣式「觀看操作示範 ↓」，與頁首的下載 DMG 主要按鈕拉開主次；手冊連結維持文字連結。

### 鉛字卡與數據帶
- 鉛字卡移除卡頭（字樣・鉛字兩枚）、每格 slug（No. 001／No. 002）、卡底（YABOMISH、字重 700・字寬 100%）、右側版本圖說與卡外規格註記；保留 `順`／`遂` 兩枚鉛字＋單行圖說（圖版一 鉛字兩枚・No. 001—002）。
- 圖說字級 10.5→11.5px、改用 `--ink-2` 並加上細分隔線；鉛字卡加高並對齊 hero 左右欄，右側預留 12px 吸收陰影與十字規線，避免超出內容右界。
- 數據帶由 4 格（12 章／14 頁／40 組／MIT）縮為 3 格（12 章／40 組／MIT），並修正 `.wrap` 水平 padding，使數字與頁首、hero 左界對齊。

### 中段與節奏
- 五項重點由 5 欄各一段說明，改為置中短標題列（5 個標題、菱形分隔），說明內容由「基本功能介紹」承載；手機隱藏分隔菱形並自然換行。
- 各區塊眉標（壹–陸等）全部移除；`.sec-head` 改為單欄 H2＋一行 intro；`section` 上下 padding 桌面 96→104px、平板 80px、手機 58px。
- 常用鍵由 12 列減為 6 列（Space／1–9／v r s f／快按 Shift／Shift+Space／,, + 碼 + Space），其餘留給手冊。
- 下載區 meta 表移除與右側需求列重複的「需求」列；版本區塊眉標移除。
- 使用手冊列表移除每章描述，只留 12 章章號與章名。
- 討論區移除眉標與重複的完整 URL 文字列；頁尾網站欄位改為 4 項主導覽。
- 共用色彩 token：淺色 `--ink-2` 調深為 `#3f3c35`、`--accent` 調深為 `#b8401b`（小字對比 ≥ 4.5:1）；深色 `--ink-2` 提亮為 `#c6c1b7`。`btn-ink:hover .sz` opacity 設為 1，避免 hover 文字對比下降。
- 保留並修正：`.eyebrow` 樣式仍供手冊版面使用；頁尾欄位標題由 `h4` 改 `h3`；五項重點標題由 `h3` 改 `p`，修正標題層級；移除重複的行動版鍵盤欄位邊框規則。

### 文案
- 特色 04：`候選窗，按你的樣子` → `候選窗，直的橫的任你選。`
- Hero 主文：`可靠、高速、打起來流暢、中英切換簡便、高速輸入不吃字；打字、查碼、翻譯與 OCR 都在本機完成，字表自備。`

## 檔案變更

- `site/src/pages/index.astro`
- `site/src/styles/letterpress.css`
- 新增 `UI-UX-REPORT.md`（本報告）
- 本次 commit 亦包含先前未提交的官網重設計檔案：`site/src/layouts/Site.astro`、`site/src/layouts/Manual.astro`、`site/src/styles/manual.css`、`site/src/content/chapters/*.md`、`site/pages/`、`site/pages-src/`、`site/public/` 圖像與示範 GIF、`.github/workflows/deploy-docs.yml`、`README.md`、`.gitignore`、`site/tailwind.config.mjs`、`site/astro.config.mjs`、`site/package.json` 等。

## 驗證

- 建置：Mac 上 `npm run build` 與 `npm run build:pages` 均完成；`dist/` 以 `rsync -az --delete` 部署至 sys101 `/var/www/yabomish/`。
- 線上檢查：首頁 HTML 主導覽 4 個連結、`.eyebrow` 於首頁為 0、`.pillar` 5 個、特色 04 新文案存在、舊文案不存在、`/manual/` 回 200；手冊章節頁引用的 `.eyebrow` 樣式正常。
- E2E（Mac headless Chrome + CDP `Emulation.setEmulatedMedia`）：
  - 桌面 1440×900：light、dark、light 全頁（`scrollWidth==clientWidth`）。
  - 手機 390×844：light、dark、light 全頁（`scrollWidth==390`，無水平溢出）。
  - 手冊章節頁 1440×900：light 截圖確認 eyebrow／側欄／內文樣式正常。
  - 主題切換：初次跟隨系統、點擊切換並寫入 localStorage、重載後保留。（沿用先前已驗證腳本。）
- 視覺檢查回合：第 1 輪（密度初版）→ 第 2 輪（置中導覽、數據帶對齊、鉛字卡尺寸與圖說對比、外框按鈕、手機導覽）→ 第 3 輪（更深次要墨色、hero 防斷字、卡片右界、手機間距）→ 第 4 輪（reviewer 回饋修正）。

## 自我審查（Ralph loop）

獨立 reviewer 子代理檢查目前 `index.astro` 與 `letterpress.css` 後提出 6 項，已處理：

1. 五項重點標題層級（`h3` 出現在 `h2` 前）→ 改為 `<p>` 並更新 CSS。
2. 淺色 accent 小字對比不足 → `--accent` 改 `#b8401b`，hover `.sz` opacity 修正。
3. 手機五項重點換行後多出分隔菱形 → `max-width:640px` 隱藏 `::before` 並縮小 gap。
4. `.eyebrow` 死碼判定 → 經全站 grep 發現手冊版面仍在使用，**保留**（reviewer 此項判斷有誤）。
5. 頁尾 `h4` 跳級 → 改 `h3` 並更新 CSS。
6. 手機鍵盤欄位重複上框線 → 移除重複規則。

## 已知取捨

- 示範 GIF 使用 `loading="lazy"`，快速全頁截圖時尚未進入 viewport 會呈現深色底；實際捲動到該區才會載入並播放。
- 官網已部署至 sys101 正式站；GitHub Pages 手冊版本需另行推送 GitHub repo 後才會更新（本次未推 GitHub）。
- 新 repo 建於私有 Forgejo：`felix/yabomish-site`（https://git.lcn.tw/felix/yabomish-site ，SSH：`ssh://git@git.lcn.tw:2222/felix/yabomish-site.git`）。

## 新 Repo 與推送

- Repo：`felix/yabomish-site`（private，default branch `main`，Forgejo id 330）。
- 推送內容：目前完整 repo 歷史＋本次官網重設計與密度調整 commit（含本報告）。

## 後續修正（同日）

- 依要求移除所有 `h1`–`h6` 標題結尾的句號：首頁 `常用鍵，一覽`、`下載與系統需求`、`使用手冊，全十二章`、`使用問題與功能建議，請到 GitHub 討論區`，以及 `site/public/mock/` 測試頁全部標題；原始碼與部署後頁面均確認無標題以 `。` 或 `.` 結尾。
- 補漏：`site/public/mock/b.html` 內 `<mark>` 包住的標題結尾句號亦已移除；改以解析標題內部文字方式掃描全部 `.astro`／`.html`／`.md`，確認原始碼與 `dist/` 所有 `h1`–`h6` 文字結尾皆無 `。` 或 `.`。
