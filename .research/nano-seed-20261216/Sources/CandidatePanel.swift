import Cocoa

// MARK: - Nano 選字框偏好（NSUserDefaults,零偏好程式——全部在輸入法選單調）

enum PanelPrefs {
    private static var defaults: UserDefaults {
        UserDefaults(suiteName: Bundle.main.bundleIdentifier ?? "") ?? .standard
    }

    /// true = 追隨游標（預設）;false = 固定視窗（可拖曳、記位）
    static var followsCursor: Bool {
        get { defaults.object(forKey: "panelFollowsCursor") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "panelFollowsCursor") }
    }

    /// 字級:小=0 中=1(預設) 大=2
    static var fontScale: Int {
        get { defaults.object(forKey: "panelFontScale") as? Int ?? 1 }
        set { defaults.set(newValue, forKey: "panelFontScale") }
    }

    static var candidateFontSize: CGFloat {
        switch fontScale { case 0: return 15; case 2: return 24; default: return 19 }
    }

    /// 固定模式的視窗位置（螢幕座標左下原點）。nil = 未拖過,用預設位。
    static var fixedOrigin: NSPoint? {
        get {
            guard let s = defaults.string(forKey: "panelFixedOrigin") else { return nil }
            return NSPointFromString(s)
        }
        set {
            if let v = newValue { defaults.set(NSStringFromPoint(v), forKey: "panelFixedOrigin") }
        }
    }
}

// MARK: - 選字框

/// 橫式候選列。品味層來自原版,規模層守 nano:
///   視覺效果底層（毛玻璃,深淺自適應)+ 圓角 + 陰影;
///   索引鍵等寬小字淡色、候選字主字級,選定項圓角高亮;
///   追隨游標 ⇄ 固定視窗（可拖、記位）;字級三檔。
/// 無翻頁、無導航——候選超過選字鍵數即截斷（嘸蝦米實務罕見）。
final class CandidatePanel {
    static let shared = CandidatePanel()

    private let panel: NSPanel
    private let backdrop: NSVisualEffectView
    private let content: CandidateContentView
    private var isVisible_ = false

    private init() {
        panel = NSPanel(contentRect: .zero,
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: true)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = false

        backdrop = NSVisualEffectView()
        backdrop.material = .popover
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.wantsLayer = true
        backdrop.layer?.cornerRadius = 8
        backdrop.layer?.masksToBounds = true

        content = CandidateContentView()
        backdrop.addSubview(content)
        panel.contentView = backdrop

        // 固定模式拖曳後記位
        NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main
        ) { [weak panel] _ in
            guard let panel, !PanelPrefs.followsCursor else { return }
            PanelPrefs.fixedOrigin = panel.frame.origin
        }
    }

    // MARK: - 公開介面（簽名不變,controller 免改）

    func show(candidates: [String], selKeys: [Character], composing: String, at point: NSPoint?) {
        guard !candidates.isEmpty else { hide(); return }
        let limit = min(candidates.count, selKeys.count, 9)
        content.configure(
            composing: composing,
            pairs: (0..<limit).map { (key: selKeys[$0], text: candidates[$0]) },
            truncated: candidates.count > limit,
            fontSize: PanelPrefs.candidateFontSize
        )
        let size = content.preferredSize
        panel.setContentSize(size)
        backdrop.frame = NSRect(origin: .zero, size: size)
        content.frame = backdrop.bounds

        let follows = PanelPrefs.followsCursor
        panel.isMovableByWindowBackground = !follows
        let origin: NSPoint
        if follows {
            origin = point ?? fallbackOrigin(size: size)
        } else {
            origin = clampedToScreen(PanelPrefs.fixedOrigin ?? defaultFixedOrigin(size: size), size: size)
        }
        panel.setFrameOrigin(origin)
        if !isVisible_ { panel.orderFront(nil); isVisible_ = true }
    }

    func hide() {
        guard isVisible_ else { return }
        panel.orderOut(nil); isVisible_ = false
    }

    // MARK: - 定位

    private func fallbackOrigin(size: NSSize) -> NSPoint {
        guard let screen = NSScreen.main else { return NSPoint(x: 200, y: 200) }
        let f = screen.visibleFrame
        return NSPoint(x: f.midX - size.width / 2, y: f.minY + 80)
    }

    private func defaultFixedOrigin(size: NSSize) -> NSPoint {
        let f = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        return NSPoint(x: f.midX - size.width / 2, y: f.minY + 96)
    }

    private func clampedToScreen(_ p: NSPoint, size: NSSize) -> NSPoint {
        for screen in NSScreen.screens where screen.visibleFrame.contains(p) {
            let f = screen.visibleFrame
            return NSPoint(
                x: min(max(p.x, f.minX), f.maxX - size.width),
                y: min(max(p.y, f.minY), f.maxY - size.height))
        }
        return defaultFixedOrigin(size: size)
    }
}

// MARK: - 內容繪製（自繪視圖:階層字級 + 選定圓角高亮）

private final class CandidateContentView: NSView {
    private var composing = ""
    private var pairs: [(key: Character, text: String)] = []
    private var truncated = false
    private var fontSize: CGFloat = 19

    private let padX: CGFloat = 11
    private let padY: CGFloat = 7
    private let pairGap: CGFloat = 13
    private let keyTextGap: CGFloat = 3

    /// 固定模式的拖曳關鍵:內容視圖蓋滿整窗,不回 true 的話
    /// isMovableByWindowBackground 會被這層吃掉,永遠拖不動。
    override var mouseDownCanMoveWindow: Bool { !PanelPrefs.followsCursor }

    func configure(composing: String, pairs: [(key: Character, text: String)],
                   truncated: Bool, fontSize: CGFloat) {
        self.composing = composing
        self.pairs = pairs
        self.truncated = truncated
        self.fontSize = fontSize
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    // MARK: 字形與量測

    private var candFont: NSFont { NSFont.systemFont(ofSize: fontSize) }
    private var keyFont: NSFont { NSFont.monospacedSystemFont(ofSize: fontSize * 0.62, weight: .regular) }
    private var compFont: NSFont { NSFont.monospacedSystemFont(ofSize: fontSize * 0.8, weight: .regular) }

    private struct Seg {
        enum Kind { case composing, key, cand, selCand, ellipsis }
        let kind: Kind
        let text: String
        let width: CGFloat
    }

    private func measure() -> (segs: [Seg], height: CGFloat) {
        var segs: [Seg] = []
        func w(_ s: String, _ f: NSFont) -> CGFloat {
            ceil((s as NSString).size(withAttributes: [.font: f]).width)
        }
        if !composing.isEmpty {
            segs.append(Seg(kind: .composing, text: composing, width: w(composing, compFont) + 8))
        }
        for (i, p) in pairs.enumerated() {
            let keyS = String(p.key)
            segs.append(Seg(kind: .key, text: keyS, width: w(keyS, keyFont)))
            let cw = w(p.text, candFont)
            segs.append(Seg(kind: i == 0 ? .selCand : .cand, text: p.text, width: cw))
        }
        if truncated {
            segs.append(Seg(kind: .ellipsis, text: "…", width: w("…", candFont)))
        }
        let h = ceil(candFont.ascender - candFont.descender + candFont.leading) + 4
        return (segs, h)
    }

    override var intrinsicContentSize: NSSize {
        let (segs, h) = measure()
        var width: CGFloat = padX * 2
        var i = 0
        while i < segs.count {
            width += segs[i].width
            // key→cand 小間距;pair→pair 大間距
            if i + 1 < segs.count {
                width += (segs[i].kind == .key) ? keyTextGap : pairGap
            }
            i += 1
        }
        return NSSize(width: ceil(width), height: h + padY * 2)
    }

    var preferredSize: NSSize { intrinsicContentSize }

    // MARK: 繪製

    override func draw(_ dirty: NSRect) {
        let (segs, contentH) = measure()
        var x = padX
        let baseline = padY + ceil(candFont.leading / 2) + 2

        for (idx, seg) in segs.enumerated() {
            switch seg.kind {
            case .composing:
                (seg.text as NSString).draw(
                    at: NSPoint(x: x, y: baseline + (fontSize - fontSize * 0.8) * 0.4),
                    withAttributes: [.font: compFont, .foregroundColor: NSColor.tertiaryLabelColor])
            case .key:
                // 索引鍵:等寬小字淡色,基線對齊候選字
                (seg.text as NSString).draw(
                    at: NSPoint(x: x, y: baseline + fontSize * 0.24),
                    withAttributes: [.font: keyFont, .foregroundColor: NSColor.secondaryLabelColor])
            case .cand, .selCand:
                if seg.kind == .selCand {
                    // 選定項（space/enter 直送者）:圓角高亮,色相隨系統 accent
                    let rectH = contentH - 2
                    let rect = NSRect(x: x - 5, y: padY - 1, width: seg.width + 10, height: rectH)
                    NSColor.controlAccentColor.withAlphaComponent(0.24).setFill()
                    NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
                }
                (seg.text as NSString).draw(
                    at: NSPoint(x: x, y: baseline),
                    withAttributes: [.font: candFont, .foregroundColor: NSColor.labelColor])
            case .ellipsis:
                (seg.text as NSString).draw(
                    at: NSPoint(x: x, y: baseline),
                    withAttributes: [.font: candFont, .foregroundColor: NSColor.tertiaryLabelColor])
            }
            x += seg.width
            if idx + 1 < segs.count {
                x += (seg.kind == .key) ? keyTextGap : pairGap
            }
        }
    }
}

// MARK: - Toast（查碼、模式提示）:同款毛玻璃,置頂中央短暫顯示

final class Toast {
    private static var panel: NSPanel?
    private static var work: DispatchWorkItem?

    static func show(_ text: String, duration: TimeInterval = 1.5) {
        work?.cancel()
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 20, weight: .medium)
        label.sizeToFit()
        let pad: CGFloat = 16
        let size = NSSize(width: label.frame.width + pad * 2, height: label.frame.height + pad)

        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: true)
        p.level = .popUpMenu
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        let bg = NSVisualEffectView()
        bg.material = .popover
        bg.blendingMode = .behindWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 10
        bg.layer?.masksToBounds = true
        bg.frame = NSRect(origin: .zero, size: size)
        label.frame.origin = NSPoint(x: pad, y: pad / 2)
        bg.addSubview(label)
        p.contentView = bg

        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            p.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.midY + 80))
        }
        panel?.orderOut(nil)
        panel = p
        p.orderFront(nil)
        let w = DispatchWorkItem { p.orderOut(nil) }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: w)
    }
}
