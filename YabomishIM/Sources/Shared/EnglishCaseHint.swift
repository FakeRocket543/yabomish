import Foundation

/// 英文模式 Caps Lock 大小寫 HUD 的純判定（不碰 NSEvent／UI）。
///
/// 只在英文模式且 Caps Lock 真的是大寫鎖定（`!capsLockToggles`）時，
/// 狀態由開→關或關→開變化才提示 `ABC`／`abc`；Shift 暫時大寫與 Caps Lock
/// 被設為中英切換鍵時都不提示。
enum EnglishCaseHint {
    static let lowerLabel = "abc"
    static let upperLabel = "ABC"

    static func label(capsLockOn: Bool) -> String {
        capsLockOn ? upperLabel : lowerLabel
    }

    static func shouldEmit(previousCapsLockOn: Bool?, capsLockOn: Bool,
                           isEnglishMode: Bool, capsLockToggles: Bool) -> Bool {
        guard isEnglishMode, !capsLockToggles else { return false }
        guard let previousCapsLockOn else { return true }
        return previousCapsLockOn != capsLockOn
    }
}
