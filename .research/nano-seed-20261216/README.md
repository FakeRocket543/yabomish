# Yabomish nano

極簡嘸蝦米輸入法——完全重寫的獨立版本，與主專案 `YabomishIM/` **不共用任何程式碼**。

## 設計原則

- **無 bin、無編譯步驟**：直接解析 `.cin` 純文字（22,778 碼約 100ms），根除 v0/v1 格式與 entryCount 遮罩一整類 bug
- **無英文模式**：按住 Shift 的按鍵一律放行給系統（暫時英文），沒有模式陷阱（issue #28 路徑 B 的根治）
- **space 誠實**：有候選送第一候選；無候選嗶聲並保留組字——**絕不靜默吞字**（issue #28 路徑 A 的根治）
- **無偏好設定程式**：全部功能在輸入法選單——「匯入字表⋯」「輸出簡體中文」
- **無網路、無聯想、無 AI**：~650KB，全離線

## 按鍵規則

| 按鍵 | 行為 |
|---|---|
| 字母/`,` `.` `'` `[` `]` | 組字（碼表 keyname 定義） |
| 唯一候選且不可加長 | 自動送字（嘸蝦米核心節奏） |
| Space / Enter | 有候選送第一候選；無候選 Space 嗶聲保留組字、Enter 丟棄 |
| 0-9 | 組字中選字（依 `%selkey`）；空組字照常送數字 |
| Backspace | 逐碼刪；空組字放行刪文 |
| Escape | 丟棄組字；空組字放行 |
| Shift+任意鍵 | 暫時英文——有組字先收尾（有候選送、無候選丟）再放行 |
| 組字超過最長碼 | 有候選先送第一候選、以本鍵起新組字；無候選嗶聲重頭 |
| 密碼欄位（Secure Input） | 完全不碰——不組字、不攔鍵 |

送字後短暫顯示查碼提示（`寸 → aa`）。

## 建置與打包

```bash
./build.sh      # → build/YabomishNano.app（universal,Developer ID 簽署）
./release.sh    # → ../Yabomish-<ver>-nano.dmg（安裝器 app 一條龍）
```

## 身分

沿用 `com.yabomishim.inputmethod.YabomishIMNano`（與舊版 nano 相同 bundle ID，
使用者重裝即覆蓋升級）；資料目錄 `~/Library/Application Support/YabomishNano/`，
與 stable 完全隔離。字表為使用者自備的 `liu.cin`（行易公司著作，本程式不附帶）。

## 測試

合成字表 harness 覆蓋全部按鍵邊界（45 項）；真實 liu.cin 煙霧測試。
無獨立 test target——測試即編譯期的 in-process harness。
