import Foundation

/// Classic Boshiamy-style full-width direct input (toggled by Shift+Space).
/// Only idle ASCII digits and the space key are converted; CIN composition,
/// candidate selection digits, and punctuation keep their existing behavior.
enum FullWidthInput {
    static let fullWidthSpace = "\u{3000}"

    static func fullWidthDigit(_ digit: Character) -> Character {
        guard let value = digit.wholeNumberValue, (0...9).contains(value),
              let scalar = UnicodeScalar(0xFF10 + value) else { return digit }
        return Character(scalar)
    }

    static func digitOutput(_ digit: Character, fullWidth: Bool) -> String {
        fullWidth ? String(fullWidthDigit(digit)) : String(digit)
    }
}
