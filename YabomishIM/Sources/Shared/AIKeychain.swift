import Foundation
import Security

/// Keychain 存取（Generic Password）：AI API key 等機密不落 plist／json——
/// plist 會被同步與備份帶走，commands.json 又是使用者可編輯檔。
/// account 為端點別名（endpoint/<名稱>）或 "default"（全域 API key）。
/// service 依資料目錄分 suite：stable=Yabomish、dev=YabomishDev——
/// 與 Constants.swift sharedDir 的目錄隔離規則同源（同機器 dev/stable
/// 共用 keychain，不隔離的話 dev 測試 key 會蓋掉 stable 在用的 key）。
/// prefs app 經 `-prefsSuite` 參數進 UserDefaults 取得同一個 suite 名。
enum AIKeychain {
    static var service: String {
        // prefs 端：-prefsSuite <bid> → UserDefaults；IM 端無此 key →
        // 依自身 bundleID 尾碼（…YabomishIM / …YabomishIMDev）判斷。
        let bid = UserDefaults.standard.string(forKey: "prefsSuite")
                  ?? Bundle.main.bundleIdentifier ?? ""
        var comp = bid.components(separatedBy: ".").last ?? ""
        if comp.hasPrefix("YabomishIM") { comp = "Yabomish" + comp.dropFirst("YabomishIM".count) }
        let dir = comp.hasPrefix("Yabomish") ? comp : "Yabomish"
        return "com.yabomish.aikey.\(dir)"
    }

    /// 讀取 account 對應機密（utf8）。不存在或讀取失敗回 nil。
    static func read(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 寫入：已存在則 SecItemUpdate（只換 kSecValueData），否則 SecItemAdd。
    /// 空字串視同刪除——呼叫端不必自己判斷。
    @discardableResult
    static func write(_ value: String, account: String) -> Bool {
        guard !value.isEmpty else { return delete(account: account) }
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemUpdate(query as CFDictionary,
                                   [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var add = query
        add[kSecValueData as String] = data
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    /// 刪除。項目本就不存在視同成功（結果語意一致）。
    @discardableResult
    static func delete(account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
