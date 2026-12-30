import Foundation

// 字級、提示窗、候選窗與 Space 拇指提示等外觀偏好。
extension PrefsStore {
    // MARK: - Font sizes

    var fontSize: Double {
        get { access(keyPath: \.fontSize); return ud.object(forKey: "fontSize") as? Double ?? 16.0 }
        set { withMutation(keyPath: \.fontSize) { ud.set(newValue, forKey: "fontSize") }; postChange() }
    }
    var fixedFontSize: Double {
        get { access(keyPath: \.fixedFontSize); return ud.object(forKey: "fixedFontSize") as? Double ?? 18.0 }
        set { withMutation(keyPath: \.fixedFontSize) { ud.set(newValue, forKey: "fixedFontSize") }; postChange() }
    }
    var toastFontSize: Double {
        get { access(keyPath: \.toastFontSize); return ud.object(forKey: "toastFontSize") as? Double ?? 36.0 }
        set { withMutation(keyPath: \.toastFontSize) { ud.set(newValue, forKey: "toastFontSize") }; postChange() }
    }
    var toastOpacity: Double {
        get { access(keyPath: \.toastOpacity); return ud.object(forKey: "toastOpacity") as? Double ?? 1.0 }
        set { withMutation(keyPath: \.toastOpacity) { ud.set(newValue, forKey: "toastOpacity") }; postChange() }
    }
    var toastFontStyle: String {
        get { access(keyPath: \.toastFontStyle); return ud.string(forKey: "toastFontStyle") ?? "system" }
        set { withMutation(keyPath: \.toastFontStyle) { ud.set(newValue, forKey: "toastFontStyle") }; postChange() }
    }

    var visualEffects: String {
        get { access(keyPath: \.visualEffects); return ud.string(forKey: "visualEffects") ?? "full" }
        set { withMutation(keyPath: \.visualEffects) { ud.set(newValue, forKey: "visualEffects") }; postChange() }
    }
    var toastTextColor: String {
        get { access(keyPath: \.toastTextColor); return ud.string(forKey: "toastTextColor") ?? "#FFFFFF" }
        set { withMutation(keyPath: \.toastTextColor) { ud.set(newValue, forKey: "toastTextColor") }; postChange() }
    }
    /// 使用者是否明確設過字色（nil = 未設，候選窗預覽回落 .labelColor 深淺自適應）
    var hasToastTextColor: Bool { ud.object(forKey: "toastTextColor") != nil }
    var toastStroke: Bool {
        get { access(keyPath: \.toastStroke); return ud.object(forKey: "toastStroke") as? Bool ?? false }
        set { withMutation(keyPath: \.toastStroke) { ud.set(newValue, forKey: "toastStroke") }; postChange() }
    }
    var toastStrokeColor: String {
        get { access(keyPath: \.toastStrokeColor); return ud.string(forKey: "toastStrokeColor") ?? "#000000" }
        set { withMutation(keyPath: \.toastStrokeColor) { ud.set(newValue, forKey: "toastStrokeColor") }; postChange() }
    }
    /// 描邊粗細（px，0.5–4.0）
    var toastStrokeWidth: Double {
        get { access(keyPath: \.toastStrokeWidth); return ud.object(forKey: "toastStrokeWidth") as? Double ?? 1.0 }
        set { withMutation(keyPath: \.toastStrokeWidth) { ud.set(newValue, forKey: "toastStrokeWidth") }; postChange() }
    }

    // MARK: - Panel

    /// 介面外觀: "auto"（跟隨系統）/ "light" / "dark"
    var appearanceMode: String {
        get { access(keyPath: \.appearanceMode); return ud.string(forKey: "appearanceMode") ?? "auto" }
        set { withMutation(keyPath: \.appearanceMode) { ud.set(newValue, forKey: "appearanceMode") }; postChange() }
    }
    var fixedAlpha: Double {
        get { access(keyPath: \.fixedAlpha); return ud.object(forKey: "fixedAlpha") as? Double ?? 0.85 }
        set { withMutation(keyPath: \.fixedAlpha) { ud.set(newValue, forKey: "fixedAlpha") }; postChange() }
    }
    var panelPosition: String {
        get { access(keyPath: \.panelPosition); return ud.string(forKey: "panelPosition") ?? "cursor" }
        set { withMutation(keyPath: \.panelPosition) { ud.set(newValue, forKey: "panelPosition") }; postChange() }
    }
    var cursorHorizontal: Bool {
        get { access(keyPath: \.cursorHorizontal); return ud.object(forKey: "cursorHorizontal") as? Bool ?? false }
        set { withMutation(keyPath: \.cursorHorizontal) { ud.set(newValue, forKey: "cursorHorizontal") }; postChange() }
    }
    var fixedAlignment: String {
        get { access(keyPath: \.fixedAlignment); return ud.string(forKey: "fixedAlignment") ?? "center" }
        set { withMutation(keyPath: \.fixedAlignment) { ud.set(newValue, forKey: "fixedAlignment") }; postChange() }
    }
    var fixedYOffset: Double {
        get { access(keyPath: \.fixedYOffset); return ud.object(forKey: "fixedYOffset") as? Double ?? 8.0 }
        set { withMutation(keyPath: \.fixedYOffset) { ud.set(newValue, forKey: "fixedYOffset") }; postChange() }
    }
    /// 固定窗底部碰撞迴避:off/raise/followCursor,預設 raise
    var fixedAvoidance: String {
        get { access(keyPath: \.fixedAvoidance); return ud.string(forKey: "fixedAvoidance") ?? "raise" }
        set { withMutation(keyPath: \.fixedAvoidance) { ud.set(newValue, forKey: "fixedAvoidance") }; postChange() }
    }
    var fixedAvoidanceGap: Double {
        get { access(keyPath: \.fixedAvoidanceGap); return ud.object(forKey: "fixedAvoidanceGap") as? Double ?? 8.0 }
        set { withMutation(keyPath: \.fixedAvoidanceGap) { ud.set(newValue, forKey: "fixedAvoidanceGap") }; postChange() }
    }
    var spaceThumbHint: Bool {
        get { access(keyPath: \.spaceThumbHint); return ud.object(forKey: "spaceThumbHint") as? Bool ?? false }
        set { withMutation(keyPath: \.spaceThumbHint) { ud.set(newValue, forKey: "spaceThumbHint") }; postChange() }
    }
    var spaceThumbHintOpacity: Double {
        get { access(keyPath: \.spaceThumbHintOpacity); return ud.object(forKey: "spaceThumbHintOpacity") as? Double ?? 0.35 }
        set { withMutation(keyPath: \.spaceThumbHintOpacity) { ud.set(newValue, forKey: "spaceThumbHintOpacity") }; postChange() }
    }
    var spaceThumbHintSize: Double {
        get { access(keyPath: \.spaceThumbHintSize); return ud.object(forKey: "spaceThumbHintSize") as? Double ?? 8.0 }
        set { withMutation(keyPath: \.spaceThumbHintSize) { ud.set(newValue, forKey: "spaceThumbHintSize") }; postChange() }
    }
    /// 拇指提示顯示時機：「cursor」僅隨游標模式（預設）；「always」固定模式也顯示
    var spaceThumbHintMode: String {
        get { access(keyPath: \.spaceThumbHintMode); return ud.string(forKey: "spaceThumbHintMode") ?? "cursor" }
        set { withMutation(keyPath: \.spaceThumbHintMode) { ud.set(newValue, forKey: "spaceThumbHintMode") }; postChange() }
    }
    /// 左手拇指提示色（左下點），"#RRGGBB"，預設 systemOrange
    var spaceThumbHintLeftColor: String {
        get { access(keyPath: \.spaceThumbHintLeftColor); return ud.string(forKey: "spaceThumbHintLeftColor") ?? "#FF9500" }
        set { withMutation(keyPath: \.spaceThumbHintLeftColor) { ud.set(newValue, forKey: "spaceThumbHintLeftColor") }; postChange() }
    }
    /// 右手拇指提示色（右下點），"#RRGGBB"，預設 systemTeal
    var spaceThumbHintRightColor: String {
        get { access(keyPath: \.spaceThumbHintRightColor); return ud.string(forKey: "spaceThumbHintRightColor") ?? "#32ADE6" }
        set { withMutation(keyPath: \.spaceThumbHintRightColor) { ud.set(newValue, forKey: "spaceThumbHintRightColor") }; postChange() }
    }
}
