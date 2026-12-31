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

    static func fullWidthLetter(_ letter: Character, upper: Bool = false) -> Character {
        let scalars = String(letter).unicodeScalars
        guard scalars.count == 1, let scalar = scalars.first else { return letter }
        let isUpper = scalar.value >= 65 && scalar.value <= 90
        let isLower = scalar.value >= 97 && scalar.value <= 122
        guard isUpper || isLower else { return letter }
        let offset = isUpper ? scalar.value - 65 : scalar.value - 97
        let base: UInt32 = (isUpper || upper) ? 0xFF21 : 0xFF41
        guard let full = UnicodeScalar(base + offset) else { return letter }
        return Character(full)
    }

    static func digitOutput(_ digit: Character, fullWidth: Bool) -> String {
        fullWidth ? String(fullWidthDigit(digit)) : String(digit)
    }
}
