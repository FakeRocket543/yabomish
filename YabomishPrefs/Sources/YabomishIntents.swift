#if !MINIMAL
import AppIntents
import Foundation

/// Shortcuts / App Intents entry points for Yabomish settings.
///
/// PoC scope (issue #65): only setting AFM pause-completion on/off is exposed.
/// The action writes the same stable suite / key as YabomishPrefs and broadcasts
/// `com.yabomish.prefsChanged`, so a running YabomishIM picks the change up immediately.
/// No network or external process is involved.
enum YabomishIntentBridge {
    static let stableSuite = "com.yabomishim.inputmethod.YabomishIM"
    static let prefsChangedNotification = Notification.Name("com.yabomish.prefsChanged")

    static func resolvedSuite() -> String {
        // Mirrors PrefsStore: wrapper/dev launches can pass `-prefsSuite <suite>`;
        // plain Shortcuts launches fall back to the stable suite.
        UserDefaults.standard.string(forKey: "prefsSuite") ?? stableSuite
    }

    static func setAFMSuggest(_ enabled: Bool, suite: String = resolvedSuite()) {
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.set(enabled, forKey: "afmSuggest")
        // deliverImmediately: Shortcuts may terminate the host soon after returning;
        // make sure a running YabomishIM receives the reload signal first.
        DistributedNotificationCenter.default().postNotificationName(
            prefsChangedNotification, object: nil, userInfo: nil, deliverImmediately: true)
    }

    static func afmSuggest(suite: String = resolvedSuite()) -> Bool {
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        return defaults.object(forKey: "afmSuggest") as? Bool ?? false
    }

    static func toggleAFMSuggest(suite: String = resolvedSuite()) -> Bool {
        let next = !afmSuggest(suite: suite)
        setAFMSuggest(next, suite: suite)
        return next
    }
}

/// Parameterless toggle for Siri / App Shortcuts (safe with an unbound phrase).
struct ToggleYabomishAFMIntent: AppIntent {
    static let title: LocalizedStringResource = "切換 Yabomish AFM 補句"
    static let description = IntentDescription("開啟或關閉 Yabomish 的 AFM 停頓補句。")

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let on = YabomishIntentBridge.toggleAFMSuggest()
        return .result(dialog: "Yabomish AFM 補句：\(on ? "開啟" : "關閉")")
    }
}

/// Explicit on/off action for Shortcuts automations.
struct SetYabomishAFMIntent: AppIntent {
    static let title: LocalizedStringResource = "設定 Yabomish AFM 補句"
    static let description = IntentDescription("開啟或關閉 Yabomish 的 AFM 停頓補句。")

    @Parameter(title: "啟用", default: false)
    var enabled: Bool

    init() {}
    init(enabled: Bool) { self.enabled = enabled }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        YabomishIntentBridge.setAFMSuggest(enabled)
        return .result(dialog: "Yabomish AFM 補句：\(enabled ? "開啟" : "關閉")")
    }
}

struct YabomishShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ToggleYabomishAFMIntent(),
            phrases: ["用 \(.applicationName) 切換 AFM 補句", "用 \(.applicationName) 開關 AFM"],
            shortTitle: "切換 AFM 補句",
            systemImageName: "text.bubble"
        )
    }
}
#endif
