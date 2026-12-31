import Foundation

/// Classic Boshiamy-style full-width direct input (toggled by Shift+Space).
/// Only idle ASCII digits, English-mode ASCII letters, and the space key are
/// converted; CIN composition, candidate selection digits, non-ASCII numeric
/// characters, and punctuation keep their existing behavior.
enum FullWidthInput {
    static let fullWidthSpace = "\u{3000}"

    static func fullWidthDigit(_ digit: Character) -> Character {
        // Only ASCII 0-9 are direct key outputs; other Unicode numeric characters
        // (Arabic-Indic, Bengali, etc.) must pass through unchanged.
        let scalars = String(digit).unicodeScalars
        guard scalars.count == 1, let scalar = scalars.first,
              scalar.value >= 48, scalar.value <= 57,
              let full = UnicodeScalar(0xFF10 + (scalar.value - 48)) else { return digit }
        return Character(full)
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
