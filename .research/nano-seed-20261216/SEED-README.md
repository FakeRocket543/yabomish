# NanoIM 種子存檔(2026-12-16 quarantine)

此目錄是 NanoIM 獨立重寫實驗的種子參考,**非產品線**。
出貨 nano = 主 codebase `-DMINIMAL` 編譯變體 + 身分替換,見 tools/variant-matrix.yaml。

## 收成價值(對照 matrix harvest_backlog)
- `Sources/CinTable.swift` — 直接解析 .cin 免 bin 編譯層(收成項 1)
- `Sources/CandidatePanel.swift` — 品味簡化選字窗視覺層:毛玻璃/階層字級(收成項 2)
- `Sources/Convert.swift` — 輸出層 t2s 語意對照(已收成至 InputEngine._commitText)
- `Sources/NanoInputController.swift` — 按鍵語意規格:space 誠實/autoCommit 預設關理由;
  無候選嗶聲行為(統一線尚無實作,決策參考)

## 已刪除(無保留價值)
- build.sh/release.sh — 平行出貨線,已由 tools/release.sh nano 取代
- Resources/Info.plist — 0.5.0 單 mode 與統一線註冊語意衝突
- Resources/t2s.json、icon_nano.* — 與 YabomishIM/Resources 重複副本
- ImportFlow/NanoPaths/AppDelegate.swift 之外的重複行為實作副本仍在 Sources/ 供對照
- build/ — 生成物
