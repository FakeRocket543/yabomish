import Cocoa

/// 字幕式 outer-stroke NSTextField。
///
/// 為什麼需要這個：NSAttributedString 的 `.strokeWidth`（含負值）畫在
/// 字形輪廓**中央**——一半往內吃掉填色、一半往外，視覺上描邊變細、字變肥。
/// 真·outer stroke 要兩段式：先畫純描邊（正值、空心），再用純填色蓋掉
/// 內側半邊——剩下可見的就是全外側描邊。
///
/// 實作：暫換 `attributedStringValue` 走兩次 `super.draw`，沿用 cell 原版
/// 定位邏輯（與一般 label 像素一致）；pass2 關 `drawsBackground` 避免背景
/// 再填一次把描邊蓋掉。strokeWidth 放大 2×——置中描邊只有外側一半可見。
final class OutlinedLabel: NSTextField {

    override func draw(_ dirtyRect: NSRect) {
        let src = attributedStringValue
        guard src.length > 0 else { super.draw(dirtyRect); return }
        let attrs = src.attributes(at: 0, effectiveRange: nil)
        let w = (attrs[.strokeWidth] as? NSNumber)?.doubleValue ?? 0
        let hasStroke = attrs[.strokeColor] != nil && w != 0

        guard hasStroke else {
            super.draw(dirtyRect)
            return
        }
        let saved = attributedStringValue
        let savedDrawsBg = drawsBackground
        defer {
            attributedStringValue = saved
            drawsBackground = savedDrawsBg
        }

        // Pass 1：純描邊——strokeWidth 2×|pct|（外側一半才可見）、
        // foreground 設透明避免內側填色干擾；去 shadow（留給填色 pass）。
        let strokeOnly = NSMutableAttributedString(attributedString: src)
        let range = NSRange(location: 0, length: strokeOnly.length)
        strokeOnly.addAttributes([
            .strokeWidth: NSNumber(value: 2 * abs(w)),
            .strokeColor: attrs[.strokeColor] ?? NSColor.black,
            .foregroundColor: NSColor.clear,
        ], range: range)
        strokeOnly.removeAttribute(.shadow, range: range)
        attributedStringValue = strokeOnly
        super.draw(dirtyRect)

        // Pass 2：純填色（strokeWidth 0 = 停用），蓋掉描邊內側半邊。
        // 關 drawsBackground：不然背景色會把剛畫好的描邊整片刷掉。
        let fillOnly = NSMutableAttributedString(attributedString: src)
        fillOnly.addAttributes([
            .strokeWidth: NSNumber(value: 0),
            .strokeColor: NSColor.clear,
        ], range: range)
        attributedStringValue = fillOnly
        drawsBackground = false
        super.draw(dirtyRect)
    }
}
