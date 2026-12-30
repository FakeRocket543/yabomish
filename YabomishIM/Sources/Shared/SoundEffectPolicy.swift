import Foundation

/// 可選回饋音效的事件。AAC 素材位於 `Resources/Sounds/<assetName>.m4a`。
/// 打字機只按鍵種分（字母、空白、退格、換行、鈴），不假造 26 個不同字母音。
enum SoundEffectEvent: String, CaseIterable, Equatable {
    case key
    case space
    case backspace
    case enter
    case bell
    case error

    /// 同一事件可有多個 take（目前只有普通敲擊有 8 個）。
    /// 常數表只建一次，避免在輸入法按鍵熱路徑上重複配置陣列／字串。
    private static let keyAssetNames = (1...8).map { String(format: "key-%02d", $0) }

    var assetNames: [String] {
        switch self {
        case .key:
            return Self.keyAssetNames
        case .space:
            return ["space"]
        case .backspace:
            return ["backspace"]
        case .enter:
            return ["return"]
        case .bell:
            return ["bell"]
        case .error:
            return ["error"]
        }
    }

    var primaryAssetName: String { assetNames[0] }

    var label: String {
        switch self {
        case .key: return "字母敲擊"
        case .space: return "空白鍵"
        case .backspace: return "退格"
        case .enter: return "換行"
        case .bell: return "行尾鈴"
        case .error: return "錯誤提示"
        }
    }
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

    static func typewriterEvent(forKeyCode keyCode: UInt16) -> SoundEffectEvent? {
        switch keyCode {
        case 49: return .space          // Space
        case 51, 117: return .backspace // Delete / Forward Delete
        case 36, 52, 76: return .enter  // Return / PowerBook & Modern Keypad Enter
        default:
            return textKeyCodes.contains(keyCode) ? .key : nil
        }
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

/// 在同一組 take 內洗牌輪播，避免連續兩次相同聲音；第一輪與上一輪結尾也不重複。
struct TypewriterRoundRobin {
    private let count: Int
    private var remaining: [Int] = []
    private var last: Int?

    init(count: Int) {
        self.count = max(0, count)
    }

    mutating func next<G: RandomNumberGenerator>(using generator: inout G) -> Int? {
        guard count > 0 else { return nil }
        if remaining.isEmpty {
            remaining = Array(0..<count)
            remaining.shuffle(using: &generator)
            if count > 1, let first = remaining.first, first == last,
               let alternate = remaining.indices.first(where: { $0 > 0 && remaining[$0] != last }) {
                remaining.swapAt(0, alternate)
            }
        }
        let value = remaining.removeFirst()
        last = value
        return value
    }
}

/// 以敲擊欄位模擬打字機行尾鈴：打字／空白向右、退格向左、換行歸零，
/// 達到 `bellInterval` 欄時響一次並重新計數。不是實際 app 排版量測。
struct TypewriterLineTracker {
    let bellInterval: Int
    private(set) var column = 0

    init(bellInterval: Int = 60) {
        self.bellInterval = max(1, bellInterval)
    }

    /// 回傳額外要播放的事件（目前只有 `.bell`），沒有則 nil。
    mutating func register(_ event: SoundEffectEvent) -> SoundEffectEvent? {
        switch event {
        case .key, .space:
            column += 1
            if column >= bellInterval {
                column = 0
                return .bell
            }
        case .backspace:
            column = max(0, column - 1)
        case .enter:
            column = 0
        case .bell, .error:
            break
        }
        return nil
    }

    mutating func reset() {
        column = 0
    }
}
