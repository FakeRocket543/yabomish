import Foundation

/// 可選回饋音效的事件。AAC 素材位於 `Resources/Sounds/<assetName>.m4a`。
/// 打字機按鍵種分（字母／數字、標點、空白、退格、換行）；字母／數字再依 keyCode 固定對應 profile。
enum SoundEffectEvent: String, CaseIterable, Equatable {
    case key
    case punctuation
    case space
    case backspace
    case enter
    case error

    /// 一般文字鍵（字母、數字、標點）的固定素材池。
    /// 常數表只建一次，避免在輸入法按鍵熱路徑上重複配置陣列／字串。
    private static let keyAssetNames = (1...8).map { String(format: "key-%02d", $0) }

    var assetNames: [String] {
        switch self {
        case .key:
            return Self.keyAssetNames
        case .punctuation:
            return ["punctuation"]
        case .space:
            return ["space"]
        case .backspace:
            return ["backspace"]
        case .enter:
            return ["return"]
        case .error:
            return ["error"]
        }
    }

    var primaryAssetName: String { assetNames[0] }

    var label: String {
        switch self {
        case .key: return "字母與數字敲擊"
        case .punctuation: return "標點符號"
        case .space: return "空白鍵"
        case .backspace: return "退格"
        case .enter: return "換行"
        case .error: return "錯誤提示"
        }
    }
}

/// 字母／數字：同一 keyCode 永遠使用同一素材與同一固定播放速度；不輪播、不隨機。
struct TypewriterKeyProfile: Equatable {
    let assetName: String
    let rate: Double
}

/// 按鍵到音效的純函式對應。只涵蓋實際文字輸入鍵與麥金塔鍵盤上的編輯鍵；
/// 方向鍵、Tab、Esc、修飾鍵、功能鍵與媒體鍵不發聲。
struct SoundTriggerPolicy {
    /// 美國／ISO／JIS 鍵盤上的文字鍵（字母、數字列、標點、數字鍵盤）。
    private static let textKeyCodes: Set<UInt16> = [
        // A S D F H G Z X C V B Q W E R Y T O U I P L J K N M
        0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17,
        31, 32, 34, 35, 37, 38, 40, 45, 46,
        // 數字列 1...0 - = 與 ISO 10
        10, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29,
        // [ ] \ ; ' , . / `
        30, 33, 39, 41, 42, 43, 44, 47, 50,
        // 數字鍵盤（不含 Enter 76，交由換行處理）
        65, 67, 69, 75, 78, 81, 82, 83, 84, 85, 86, 87, 88, 89, 91, 92,
        // JIS 專有鍵
        93, 94, 95,
    ]

    /// 標點與符號鍵（含數字列 - =、[ ] \ ; ' , . / ` 與數字鍵盤符號）。
    private static let punctuationKeyCodes: Set<UInt16> = [
        10, 24, 27, 30, 33, 39, 41, 42, 43, 44, 47, 50,
        65, 67, 69, 75, 78, 81,
        93, 94, 95,
    ]

    static func typewriterEvent(forKeyCode keyCode: UInt16) -> SoundEffectEvent? {
        switch keyCode {
        case 49: return .space          // Space
        case 51, 117: return .backspace // Delete / Forward Delete
        case 36, 52, 76: return .enter  // Return / PowerBook & Modern Keypad Enter
        default:
            if punctuationKeyCodes.contains(keyCode) { return .punctuation }
            return textKeyCodes.contains(keyCode) ? .key : nil
        }
    }

    /// 字母／數字的固定聲音：以實體 keyCode 決定 take 與固定的 ±3% 播放速度。
    /// 8 個 take 與 13 段速度的最小公倍數是 104；標準鍵盤 keyCode 0–103 內，
    /// 每個鍵都有唯一且固定的 (take, rate) 組合，同一個鍵每次都一模一樣。
    static func typewriterKeyProfile(forKeyCode keyCode: UInt16) -> TypewriterKeyProfile {
        let code = Int(keyCode)
        let takes = SoundEffectEvent.key.assetNames
        let assetName = takes[code % takes.count]
        let step = (code % 13) - 6
        let rate = 1.0 + Double(step) * 0.005
        return TypewriterKeyProfile(assetName: assetName, rate: rate)
    }
}

enum SoundEffectPolicy {
    static func normalizedVolume(_ value: Double) -> Double {
        min(1.0, max(0.0, value))
    }

    /// 安全輸入欄位（密碼／金鑰提示）與按鍵自動重複一律不播放。
    static func shouldPlayTypewriter(enabled: Bool, secureInput: Bool, isRepeat: Bool) -> Bool {
        enabled && !secureInput && !isRepeat
    }
}

/// 同一錯誤短時間內只提醒一次；時間由呼叫端注入以便測試。
struct ErrorSoundDebounce {
    let interval: TimeInterval
    private var lastPlayedAt: TimeInterval?

    init(interval: TimeInterval = 0.9) {
        self.interval = max(0, interval)
    }

    mutating func shouldPlay(now: TimeInterval, enabled: Bool, secureInput: Bool) -> Bool {
        guard enabled, !secureInput else { return false }
        if let lastPlayedAt, now - lastPlayedAt < interval { return false }
        lastPlayedAt = now
        return true
    }

    mutating func reset() {
        lastPlayedAt = nil
    }
}
