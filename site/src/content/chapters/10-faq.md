---
title: "常見問題"
order: 10
---

---

## 安裝

### Q：安裝後在輸入方式列表找不到 Yabomish？

登出再登入（或重新開機）。macOS 有時需要重新載入輸入法列表，才會顯示新安裝的輸入方式。

登入後前往：**系統設定 → 鍵盤 → 輸入方式 → 「+」**，在列表中找到「Yabomish」加入即可。

### Q：編譯失敗？

請確認：

1. 已安裝 Xcode Command Line Tools：
   ```bash
   xcode-select --install
   ```
2. macOS 版本為 **14.0（Sonoma）** 以上
3. 處理器為 Apple Silicon 或 Intel 皆可（universal 二進位）

---

## 使用

### Q：打字沒有候選字？

確認已匯入嘸蝦米字表。開啟設定程式（YabomishPrefs.app），前往 **輸入** 分頁 → **匯入字表⋯** → 選擇你的 `liu.cin` 檔案。

匯入後字表會在裝置上編譯為 `liu.bin`，過程約數秒。

### Q：聯想建議太多／太少？

前往設定程式 → **一般詞庫**（專業詞典為 **專業詞庫**）分頁：

- 調整各詞庫的開關（逐一啟用或停用）
- 拖拉調整詞庫優先順序
- 或直接關閉聯想輸入功能

### Q：想用台灣用詞，不想看到中國用詞？

設定程式 → **聯想** → **用詞習慣** → 選擇「**臺灣用詞**」。

中國用詞不會完全消失，而是會被**降權**——排到候選列表的後面。這樣偶爾需要時仍然找得到。

### Q：候選字窗不見了？

可能發生在全螢幕 App 中。嘗試：

- 設定程式 → **候選窗** → **選字窗位置** → 切換為「**固定位置**」；或在候選窗右鍵選單點「切換到固定位置」（游標模式下唯一面板內路徑）
- 固定位置模式下，候選字窗會顯示在螢幕固定位置，不受 App 視窗影響

### Q：Chrome 網址列候選字窗位置不對？

此問題已在 **v0.3.44** 修正。請更新到最新版本。

如更新後仍有問題，可切換到固定位置模式作為替代方案。

### Q：某些 App 中候選字窗不顯示？

部分 GPU 終端（如 Ghostty）可能回傳無效的游標座標。Yabomish 偵測到無效座標時，會自動 fallback 到固定位置模式。

如果自動 fallback 未生效，請手動切換到固定位置模式。

### Q：切到英文後，右上角 menu bar 圖示為什麼還是炸蝦？

menu bar 圖示顯示的是 macOS 的**輸入方式（Input Source）**，不是 Yabomish 內部的「中英模式」。Shift／Caps Lock 只切換 Yabomish 內部模式，系統仍視為使用 Yabomish，所以圖示維持炸蝦；這不是設定漏開（macOS 一個輸入方式只對應一個圖示）。目前模式請看螢幕中央的 HUD：中文「Yabo」／英文「A」（英文 Caps Lock 大小寫另顯示 `abc`／`ABC`）。

若你要 menu bar 圖示變成 A，請切換到系統的 **ABC** 英數輸入（Fn／Globe、Control+Space 或自訂輸入方式快捷鍵；也可在系統設定把 Caps Lock 設為切換拉丁／非拉丁輸入方式）。切到 ABC 後會離開 Yabomish 內部英文模式，英文聯想、英文接續預測、AFM 英文續寫與 `,,` 指令等不會作用。

---

## 資料

### Q：記憶體佔用多少？

約 **70MB**，但大部分是 mmap 虛擬記憶體。

作業系統會按需載入頁面，實際佔用的實體 RAM 遠小於此數字。這是正常現象，不需擔心。

### Q：字頻學習資料在哪？

```
~/Library/Application Support/Yabomish/freq.db
```

這是一個 SQLite 資料庫（WAL 模式）。如需重置字頻統計，輸入 `,,RS` + 空白鍵。

### Q：可以跨機同步嗎？

可以：設定程式「關於」頁底部有**同步資料夾**選擇器，選 iCloud Drive 或 Dropbox 等共用路徑即可（也可 `defaults write` 設 `syncFolder`；詳見[第七章 7.3](/yabomish/chapters/07-shortcuts-and-extensions)）。同步範圍包含字頻學習資料和擴充表；一般單機使用不需要設定。

### Q：liu.cin 會上傳嗎？

**不會**。字表在裝置上編譯為 `.bin`，完全離線處理，不會上傳到任何伺服器。

---

## 疑難排解

### Q：如何開啟 Debug 模式？

設定程式 → **介面** → 開啟「**除錯記錄**」。

日誌會寫入：

```
~/Library/Application Support/Yabomish/debug.log
```

回報問題時，請附上此日誌檔的相關片段。

### Q：如何完全移除 Yabomish？

執行安裝腳本並選擇移除選項：

```bash
cd yabomish
./yabomish.sh
```

選擇 **5) 移除 Yabomish**。會刪除：

- `/Library/Input Methods/YabomishIM.app`
- `/Applications/YabomishPrefs.app`

移除過程中會詢問是否一併刪除使用者資料（`~/Library/Application Support/Yabomish/`）。如果你打算日後重新安裝，建議保留使用者資料以保存字頻學習紀錄。

---
