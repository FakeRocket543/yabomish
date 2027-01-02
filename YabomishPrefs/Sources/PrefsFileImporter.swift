import Foundation

/// 匯入結果回饋（成功／失敗共用同一個 alert）
struct ImportResult: Identifiable {
    let id = UUID()
    let success: Bool
    let title: String
    let message: String

    init(success: Bool, title: String = "", message: String) {
        self.success = success
        self.title = title
        self.message = message
    }
}

/// 字表／擴充表匯入：純檔案操作。回傳要顯示的 alert，@State 由呼叫端持有。
enum PrefsFileImporter {
    /// 正規資料目錄：~/Library/Application Support/<dataDirName>
    /// （stable=Yabomish、dev=YabomishDev —— 依 PrefsStore 的 suite 區分，
    ///  dev 設定程式匯入字表不會寫到 stable 目錄）
    static func sharedDir(dataDirName: String) -> String {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent(dataDirName, isDirectory: true).path
    }

    static func formatBytes(_ n: Int64) -> String {
        if n >= 1_048_576 { return String(format: "%.1f MB", Double(n) / 1_048_576.0) }
        if n >= 1024 { return String(format: "%.0f KB", Double(n) / 1024.0) }
        return "\(n) 位元組"
    }

    /// 匯入字表／擴充表：`.cin` 寫入目前選定字表的獨立路徑（不覆蓋嘸蝦米 liu.cin）；
    /// 擴充表放入 tables/ 保留原檔名（CINTable.loadExtras 逐一把 *.txt 疊加上去）。
    /// 回傳的 `cinChanged` 為 true 時，呼叫端應重新讀取字表狀態。
    static func importTable(from url: URL, sharedDir: String,
                            profile: CINTableProfile) -> (result: ImportResult, cinChanged: Bool) {
        switch url.pathExtension.lowercased() {
        case "cin":
            do {
                try CINTableStorage.validateCINForProfile(srcURL: url, profile: profile)
            } catch {
                return (ImportResult(success: false, message: error.localizedDescription), false)
            }
            return importFile(from: url,
                              to: profile.cinPath(baseDir: sharedDir),
                              clearCompiledCache: true,
                              clearBinPath: profile.binPath(baseDir: sharedDir),
                              displayName: profile.displayName)
        case "txt":
            return importFile(from: url, to: sharedDir + "/tables/" + url.lastPathComponent,
                              clearCompiledCache: false, clearBinPath: nil, displayName: nil)
        default:
            return (ImportResult(success: false,
                                 message: "不支援的檔案類型「.\(url.pathExtension)」。\n請選擇 .cin 主字表或 .txt 擴充表。"), false)
        }
    }

    private static func importFile(from src: URL, to dest: String, clearCompiledCache: Bool,
                                   clearBinPath: String?, displayName: String?) -> (result: ImportResult, cinChanged: Bool) {
        let fm = FileManager.default
        do {
            // 來源驗證：存在且非空
            let srcSize = (try fm.attributesOfItem(atPath: src.path)[.size] as? NSNumber)?.int64Value ?? 0
            guard srcSize > 0 else {
                return (ImportResult(success: false, message: "檔案是空的：\(src.lastPathComponent)"), false)
            }
            // .cin 內容嗅探：正規 .cin 必含 %chardef 段（只讀前 64KB）
            if clearCompiledCache {
                let head: String = {
                    guard let fh = try? FileHandle(forReadingFrom: src),
                          let data = try? fh.read(upToCount: 65536) else { return "" }
                    try? fh.close()
                    return String(decoding: data, as: UTF8.self)
                }()
                guard head.contains("%chardef") else {
                    return (ImportResult(success: false,
                                         message: "這不像正規 .cin 字表（找不到 %chardef 段）：\n\(src.lastPathComponent)"), false)
                }
            }
            try fm.createDirectory(atPath: (dest as NSString).deletingLastPathComponent,
                                   withIntermediateDirectories: true)
            // 原子替換：先拷到同目錄暫存檔再取代，失敗不會弄丟舊表
            let tmp = dest + ".tmp-\(UUID().uuidString.prefix(8))"
            defer { try? fm.removeItem(atPath: tmp) }  // 成功時已搬走，此為失敗殘留清理
            try fm.copyItem(atPath: src.path, toPath: tmp)
            let destURL = URL(fileURLWithPath: dest)
            if fm.fileExists(atPath: dest) {
                _ = try fm.replaceItemAt(destURL, withItemAt: URL(fileURLWithPath: tmp))
            } else {
                try fm.moveItem(atPath: tmp, toPath: dest)
            }
            // 清除輸入法真正的編譯快取（對應字表的 .bin）；reload 端另有 mtime 檢查雙保險
            if clearCompiledCache, let clearBinPath { try? fm.removeItem(atPath: clearBinPath) }
            // 目的地驗證：存在且非空
            let destSize = (try? fm.attributesOfItem(atPath: dest)[.size] as? NSNumber)?.int64Value ?? 0
            guard fm.fileExists(atPath: dest), destSize > 0 else {
                return (ImportResult(success: false, message: "複製後驗證失敗：\n\(dest)"), false)
            }
            // 通知輸入法即時重載（AppDelegate 監聽 com.yabomish.reloadTables）
            DistributedNotificationCenter.default().post(name: .init("com.yabomish.reloadTables"), object: nil)
            let label = displayName.map { " \($0) 的" } ?? ""
            return (ImportResult(success: true,
                                 message: "已匯入\(label) \(src.lastPathComponent)（\(destSize) 位元組）→\n\(dest)\n輸入法已收到重載通知。"),
                    clearCompiledCache)
        } catch {
            return (ImportResult(success: false, message: error.localizedDescription), false)
        }
    }
}
