import AppKit
import SwiftUI

/// 候選字體／字色／描邊的 SwiftUI 預覽輔助——與 IM 端 TextStyle 對應，
/// 讓設定程式內預覽與實際候選窗一致。
enum CandidateFontStyle {
    static func nsFont(style: String, size: CGFloat, bold: Bool) -> NSFont {
        let weight: NSFont.Weight = bold ? .bold : .regular
        switch style {
        case "rounded":
            if let f = namedFont("Yuanti TC", size: size, weight: weight) { return f }
            if let desc = NSFont.systemFont(ofSize: size, weight: weight).fontDescriptor.withDesign(.rounded),
               let f = NSFont(descriptor: desc, size: size) { return f }
        case "serif", "heiti", "kaiti":
            let names: [String]
            switch style {
            case "serif": names = ["Songti TC"]
            case "heiti": names = ["PingFang TC", "Heiti TC"]
            default:      names = ["Kaiti TC", "STKaiti"]
            }
            for n in names {
                if let f = namedFont(n, size: size, weight: weight) { return f }
            }
        default:
            break
        }
        return NSFont.systemFont(ofSize: size, weight: weight)
    }

    private static func namedFont(_ name: String, size: CGFloat, weight: NSFont.Weight) -> NSFont? {
        guard let base = NSFont(name: name, size: size) else { return nil }
        guard weight.rawValue >= NSFont.Weight.semibold.rawValue,
              let bold = NSFont(descriptor: base.fontDescriptor.withSymbolicTraits(.bold),
                                size: size) else { return base }
        return bold
    }

    static func color(_ hex: String, fallback: Color = .white) -> Color {
        Color(hex: hex, fallback: fallback)
    }
}
