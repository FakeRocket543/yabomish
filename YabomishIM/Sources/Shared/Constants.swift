import Foundation

enum AppConstants {
    #if os(iOS)
    static let appGroupID = "group.com.yabomishim.keyboard"
    static let bundleIDApp = "com.yabomishim.app"
    static let bundleIDKeyboard = "com.yabomishim.app.keyboard"

    static var sharedDir: String {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?.path
            ?? NSHomeDirectory() + "/Documents"
    }
    #else
    static let sharedDir: String = {
        // 依 bundle ID 尾碼取目錄：stable=Yabomish、dev 變體（YabomishDev）各自獨立，
        // 實驗不會弄髒正式版字頻/語料。不用 CFBundleName：build script 會把它設成
        // app 名（YabomishIM / YabomishDev），顯示名不該決定資料目錄。
        let bid = Bundle.main.bundleIdentifier ?? ""
        var comp = bid.components(separatedBy: ".").last ?? ""
        // app 名與資料名之間只差 "IM"：YabomishIM→Yabomish、
        // YabomishIMDev→YabomishDev、YabomishIME2E→YabomishE2E（YABOMISH_BID 變體沿用）
        if comp.hasPrefix("YabomishIM") { comp = "Yabomish" + comp.dropFirst("YabomishIM".count) }
        let dirName = comp.hasPrefix("Yabomish") ? comp : "Yabomish"
        let dir: URL
        if let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            dir = appSupport.appendingPathComponent(dirName)
        } else {
            dir = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/\(dirName)")
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        hardenDirectory(at: dir.path)
        return dir.path
    }()

    /// 收緊本機 Application Support 權限：目錄 0700、敏感檔 0600。
    /// internal 供安全回歸測試以臨時目錄驗證。
    static func hardenDirectory(at path: String) {
        let fm = FileManager.default
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
        for name in [
            "freq.db", "freq.db-wal", "freq.db-shm",
            "commands.json", "ai-endpoints.json",
            "user_snippets.json", "tables/user_shortcuts.txt",
            "liu.cin", "liu.bin",
            "cangjie3.cin", "cangjie3.bin",
            "cangjie5.cin", "cangjie5.bin",
            "cangjie-quick.cin", "cangjie-quick.bin",
            "array30.cin", "array30.bin",
            "dayi.cin", "dayi.bin",
            "active_cin_table.txt",
            "command_leaders.json",
            "word_quick.tsv",
            "word_quick_personal.tsv",
            "debug.log", "debug.log.old",
        ] {
            let p = path + "/" + name
            if fm.fileExists(atPath: p) {
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: p)
            }
        }
    }
    #endif

    static var cinPath: String {
        let primary = sharedDir + "/liu.cin"
        if FileManager.default.fileExists(atPath: primary) { return primary }
        // Legacy fallback: ~/Library/YabomishIM/liu.cin
        let legacy = NSHomeDirectory() + "/Library/YabomishIM/liu.cin"
        if FileManager.default.fileExists(atPath: legacy) { return legacy }
        return primary
    }
    static var freqPath: String { sharedDir + "/freq.db" }
    static var tablesDir: String { sharedDir + "/tables" }
    static var wordQuickPath: String { sharedDir + "/word_quick.tsv" }
}
