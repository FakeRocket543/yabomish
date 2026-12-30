import Foundation

// 系統翻譯（,,TR）偏好。
extension YabomishPrefs {
    /// `,,TR` 系統翻譯的目標語言（預設繁體中文；僅接受 TranslationSupport.targets 清單）
    static var translationTargetLanguage: String {
        get { snapshotValue(\.translationTargetLanguage) }
        set {
            defaults.set(TranslationSupport.normalizedTarget(newValue), forKey: "translationTargetLanguage")
            refreshSnapshot()
        }
    }

    /// 自定義 `,,TR<alias>` 翻譯指令（JSON 物件字串：alias → 目標語言代碼）
    static var translationCustomCommands: String {
        get { snapshotValue(\.translationCustomCommands) }
        set {
            if newValue.isEmpty {
                defaults.removeObject(forKey: "translationCustomCommands")
            } else {
                defaults.set(newValue, forKey: "translationCustomCommands")
            }
            refreshSnapshot()
        }
    }
}
