import Cocoa

/// 字幕式 outer-stroke NSTextField。
///
/// 為什麼需要這個：NSAttributedString 的 `.strokeWidth`（含負值）畫在
/// 字形輪廓**中央**——一半往內吃掉填色、一半往外，視覺上描邊變細、字變肥。
/// 真·outer stroke 要兩段式：先畫純描邊（正值、空心），再用純填色蓋掉
/// 內側半邊——剩下可見的就是全外側描邊。
///
/// 實作：不換 `attributedStringValue`（view-level setter 會標 dirty →
/// 重繪風暴），直接對同一份 attr string 手動 `draw(in:)` 兩次。
/// 定位用 `cell.drawingRect(forBounds:)`＋paragraphStyle 帶 alignment/
/// lineBreakMode；`self.shadow`（hcShadow，view-level）在填色 pass 手動套用。
final class OutlinedLabel: NSTextField {

    override func draw(_ dirtyRect: NSRect) {
        let src = attributedStringValue
        guard src.length > 0 else { super.draw(dirtyRect); return }
        let attrs = src.attributes(at: 0, effectiveRange: nil)
        let w = (attrs[.strokeWidth] as? NSNumber)?.doubleValue ?? 0
        guard attrs[.strokeColor] != nil, w != 0 else {
            super.draw(dirtyRect)
            return
        }

        // 文字繪製範圍：沿用 cell 的 drawingRect（含 NSTextField 內縮與置中）。
        let rect = cell?.drawingRect(forBounds: bounds) ?? bounds

        // 反白底：跟 cell 一樣先整格鋪背景色（cornerRadius 由 layer clip）。
        if drawsBackground, let bg = backgroundColor {
            bg.setFill()
            bounds.fill()
        }

        // alignment/lineBreakMode 是 cell 屬性，手動 draw(in:) 不吃——
        // 以 paragraphStyle 補上（fixedLabel 是 .center，漏了會跑掉）。
        let para = NSMutableParagraphStyle()
        para.alignment = alignment
        para.lineBreakMode = lineBreakMode
        let range = NSRange(location: 0, length: src.length)

        // Pass 1：純描邊——strokeWidth 2×|pct|（置中描邊只有外側一半可見）、
        // foreground 設透明避免內側填色；拿掉 .shadow（留給填色 pass）。
        let strokeOnly = NSMutableAttributedString(attributedString: src)
        strokeOnly.addAttributes([
            .strokeWidth: NSNumber(value: 2 * abs(w)),
            .strokeColor: attrs[.strokeColor] ?? NSColor.black,
            .foregroundColor: NSColor.clear,
            .paragraphStyle: para,
        ], range: range)
        strokeOnly.removeAttribute(.shadow, range: range)
        strokeOnly.draw(in: rect)

        // Pass 2：純填色（strokeWidth 0 = 停用），蓋掉描邊內側半邊。
        // attrs 內的 .shadow（fixed hc 一般列）保留在原 attr 裡跟著畫；
        // view-level label.shadow（cursor hc 全列）用 context 手動補。
        let fillOnly = NSMutableAttributedString(attributedString: src)
        fillOnly.addAttributes([
            .strokeWidth: NSNumber(value: 0),
            .strokeColor: NSColor.clear,
            .paragraphStyle: para,
        ], range: range)
        if let sh = shadow {
            let ctx = NSGraphicsContext.current
            ctx?.saveGraphicsState()
            ctx?.cgContext.setShadow(offset: sh.shadowOffset,
                                     blur: sh.shadowBlurRadius,
                                     color: sh.shadowColor?.cgColor)
            fillOnly.draw(in: rect)
            ctx?.restoreGraphicsState()
        } else {
            fillOnly.draw(in: rect)
        }
    }
}
