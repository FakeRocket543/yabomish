import Foundation

// 系統翻譯（,,TR）與 Context Switcher 偏好。
extension PrefsStore {
    // MARK: - Translation

    /// `,,TR` system translation target language (used by both stable and nano).
    var translationTargetLanguage: String {
        get {
            access(keyPath: \.translationTargetLanguage)
            return TranslationSupport.normalizedTarget(ud.string(forKey: "translationTargetLanguage") ?? "zh-Hant")
        }
        set {
            withMutation(keyPath: \.translationTargetLanguage) {
                ud.set(TranslationSupport.normalizedTarget(newValue), forKey: "translationTargetLanguage")
            }
            postChange()
        }
    }

    /// 自定義 `,,TR<alias>` 翻譯指令（JSON 物件字串：alias → 目標語言代碼）
    var translationCustomCommands: String {
        get {
            access(keyPath: \.translationCustomCommands)
            return ud.string(forKey: "translationCustomCommands") ?? ""
        }
        set {
            withMutation(keyPath: \.translationCustomCommands) {
                if newValue.isEmpty {
                    ud.removeObject(forKey: "translationCustomCommands")
                } else {
                    ud.set(newValue, forKey: "translationCustomCommands")
                }
            }
            postChange()
        }
    }
}

#if !MINIMAL
extension PrefsStore {
    // MARK: - Context Switcher

    var currentContext: String? {
        get { access(keyPath: \.currentContext); return ud.string(forKey: "currentContext") }
        set { withMutation(keyPath: \.currentContext) { ud.set(newValue, forKey: "currentContext") }; postChange() }
    }
}
#endif
