import Cocoa
import Carbon

/// Content view for the floating mode indicator. It owns hit-testing so the
/// label never swallows clicks/drags, and provides a tracking area for the
/// hover-to-reveal behavior.
final class ModeIndicatorContentView: NSView {
    var onClick: (() -> Void)?
    var onRightClick: (() -> Void)?
    var onDragEnd: ((NSPoint) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?

    private var dragStartMouse: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero
    private var dragging = false
    private var trackingArea: NSTrackingArea?

    override var acceptsFirstResponder: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { self }

    override func mouseDown(with event: NSEvent) {
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = window?.frame.origin ?? .zero
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        let loc = NSEvent.mouseLocation
        let dx = loc.x - dragStartMouse.x
        let dy = loc.y - dragStartMouse.y
        if !dragging && (abs(dx) > 2 || abs(dy) > 2) { dragging = true }
        guard dragging, let window else { return }
        window.setFrameOrigin(NSPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        if dragging, let window {
            onDragEnd?(window.frame.origin)
        } else {
            onClick?()
        }
        dragging = false
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { onHoverChanged?(true) }
    override func mouseExited(with event: NSEvent) { onHoverChanged?(false) }
}

/// Floating pill used for the optional Windows-style bottom-right indicator.
/// Non-activating, never takes key focus, joins all Spaces and stays out of
/// the Dock; it is shown only while Yabomish is the selected Input Source.
final class ModeIndicatorPanel: NSPanel {
    let content = ModeIndicatorContentView()
    private let label = NSTextField(labelWithString: "")
    private var backdrop: NSView?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0,
                                       width: ModeIndicatorPolicy.floatingMinWidth,
                                       height: ModeIndicatorPolicy.floatingHeight),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        content.frame = NSRect(origin: .zero,
                               size: NSSize(width: ModeIndicatorPolicy.floatingMinWidth,
                                            height: ModeIndicatorPolicy.floatingHeight))
        content.autoresizingMask = [.width, .height]
        content.addSubview(label)
        self.contentView = content

        label.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        label.alignment = .center
        label.lineBreakMode = .byClipping
        label.isBordered = false
        label.isEditable = false
        label.isSelectable = false
        label.drawsBackground = false
        label.textColor = .labelColor
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Update the pill text and surface; resizes the panel while preserving
    /// its current origin. The controller clamps/repositions afterwards.
    func update(text: String, appearance: NSAppearance?) {
        self.appearance = appearance
        applyLabelStyle(text)
        label.sizeToFit()
        let labelWidth = ceil(label.frame.width)
        let labelHeight = ceil(label.frame.height)
        let size = NSSize(width: max(labelWidth + 28, ModeIndicatorPolicy.floatingMinWidth),
                          height: max(ModeIndicatorPolicy.floatingHeight, labelHeight + 12))
        setFrame(NSRect(origin: frame.origin, size: size), display: true)
        content.frame = NSRect(origin: .zero, size: size)
        applyBackdrop(size: size)
        label.frame = NSRect(x: 0, y: (size.height - labelHeight) / 2,
                             width: size.width, height: labelHeight)
    }

    /// 右下狀態窗沿用候選字體的字型／字色／描邊（toastFontStyle 等），
    /// 字級與背景透明度由自己的 modeIndicatorFontSize／modeIndicatorBgOpacity 控制。
    private func applyLabelStyle(_ text: String) {
        let fontSize = YabomishPrefs.modeIndicatorFontSize
        let style = YabomishPrefs.toastFontStyle
        let font: NSFont = style == "system"
            ? NSFont.systemFont(ofSize: fontSize, weight: .semibold)
            : TextStyle.font(style: style, size: fontSize, weight: .semibold)
        let textColor = Self.customTextColor() ?? NSColor.labelColor
        label.font = font
        label.textColor = textColor
        // attributedStringValue 會依段落樣式排版；不顯式指定置中會退回靠左。
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byClipping
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor,
            .paragraphStyle: paragraph
        ]
        if YabomishPrefs.toastStroke {
            attrs[.strokeColor] = TextStyle.color(YabomishPrefs.toastStrokeColor, fallback: .black)
            attrs[.strokeWidth] = TextStyle.strokePercent(px: YabomishPrefs.toastStrokeWidth,
                                                          fontSize: fontSize)
        }
        label.attributedStringValue = NSAttributedString(string: text, attributes: attrs)
        label.alignment = .center
    }

    /// 使用者明確設過 toastTextColor 才用自訂色；否則跟隨 .labelColor 深淺自適應。
    private static func customTextColor() -> NSColor? {
        guard YabomishPrefs.defaults.object(forKey: "toastTextColor") != nil else { return nil }
        return TextStyle.color(YabomishPrefs.toastTextColor, fallback: .labelColor)
    }

    private func applyBackdrop(size: NSSize) {
        backdrop?.removeFromSuperview()
        let rect = NSRect(origin: .zero, size: size)
        let radius = size.height / 2
        let view: NSView
        switch YabomishPrefs.visualEffects {
        case "none":
            let flat = FlatBackdropView(frame: rect)
            flat.radius = radius
            view = flat
        case "full":
            if #available(macOS 26.0, *) {
                let glass = NSGlassEffectView(frame: rect)
                glass.cornerRadius = radius
                view = glass
            } else {
                view = Self.hudBackdrop(frame: rect, radius: radius)
            }
        default:
            view = Self.hudBackdrop(frame: rect, radius: radius)
        }
        view.alphaValue = YabomishPrefs.modeIndicatorBgOpacity
        content.addSubview(view, positioned: .below, relativeTo: label)
        backdrop = view
    }

    private static func hudBackdrop(frame: NSRect, radius: CGFloat) -> NSVisualEffectView {
        let v = NSVisualEffectView(frame: frame)
        v.material = .hudWindow
        v.state = .active
        v.wantsLayer = true
        v.layer?.cornerRadius = radius
        v.layer?.masksToBounds = true
        return v
    }
}

/// Owns the optional persistent mode indicator for one IM process. The system
/// menu bar icon stays untouched; this adds either a separate NSStatusItem or
/// a floating pill, never both.
final class ModeIndicatorController: NSObject {
    static let shared = ModeIndicatorController()

    private var statusItem: NSStatusItem?
    private var panel: ModeIndicatorPanel?
    private var englishMode = false
    private var isHovered = false
    private var idleWork: DispatchWorkItem?
    private var started = false
    private var prefsToken: NSObjectProtocol?
    private var inputSourceToken: NSObjectProtocol?
    private var screenToken: NSObjectProtocol?

    private override init() {
        super.init()
    }

    deinit {
        if let prefsToken { DistributedNotificationCenter.default().removeObserver(prefsToken) }
        if let inputSourceToken { DistributedNotificationCenter.default().removeObserver(inputSourceToken) }
        if let screenToken { NotificationCenter.default.removeObserver(screenToken) }
    }

    /// Called once from AppDelegate after launch. Idempotent.
    func start() {
        guard !started else { refresh(); return }
        started = true
        if let session = YabomishInputController.activeSession {
            englishMode = session.engine.isEnglishMode
        }
        prefsToken = DistributedNotificationCenter.default().addObserver(
            forName: .init("com.yabomish.prefsChanged"), object: nil, queue: .main
        ) { [weak self] _ in self?.preferencesChanged() }
        inputSourceToken = DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.Carbon.TISNotifySelectedKeyboardInputSourceChanged"),
            object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
        screenToken = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.screenParametersChanged() }
        refresh()
    }

    /// Called on activation/mode changes. `sourceSelected` can be forced by
    /// activation so a transient TIS read can never hide the indicator.
    func update(englishMode: Bool, sourceSelected: Bool? = nil) {
        guard started else { return }
        self.englishMode = englishMode
        refresh(sourceSelected: sourceSelected)
        noteActivity()
    }

    /// Called after a session deactivates: keep the last mode visible while
    /// Yabomish is still the selected Input Source, hide immediately on ABC.
    func sessionEnded() {
        guard started else { return }
        refresh()
    }

    /// Called for every key event so an idle floating pill wakes up.
    func noteActivity() {
        guard started, ModeIndicatorPolicy.showsFloating(style: YabomishPrefs.modeIndicatorStyle),
              let panel, panel.isVisible else { return }
        cancelIdleWork()
        if abs(panel.alphaValue - ModeIndicatorPolicy.activeAlpha) > 0.001 {
            animateAlpha(ModeIndicatorPolicy.activeAlpha)
        }
        if !isHovered { scheduleIdleWork() }
    }

    private func preferencesChanged() {
        guard started else { return }
        refresh()
    }

    private func screenParametersChanged() {
        guard started else { return }
        refresh()
    }

    private func refresh(sourceSelected: Bool? = nil) {
        let style = ModeIndicatorPolicy.normalizedStyle(YabomishPrefs.modeIndicatorStyle)
        let selected = sourceSelected ?? Self.isYabomishInputSourceSelected()
        let visible = ModeIndicatorPolicy.shouldShow(style: style, yabomishSelected: selected)
        updateMenubar(visible: visible && ModeIndicatorPolicy.showsMenubar(style: style))
        updateFloating(visible: visible && ModeIndicatorPolicy.showsFloating(style: style))
    }

    // MARK: - Menubar status item

    private func updateMenubar(visible: Bool) {
        guard visible else {
            if let statusItem {
                NSStatusBar.system.removeStatusItem(statusItem)
                self.statusItem = nil
            }
            return
        }
        if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            if let button = item.button {
                button.target = self
                button.action = #selector(menubarClicked)
                button.sendAction(on: [.leftMouseUp])
                button.font = NSFont.systemFont(ofSize: 13, weight: .medium)
                button.setAccessibilityLabel("Yabomish 中英模式")
            }
            statusItem = item
        }
        guard let button = statusItem?.button else { return }
        button.title = ModeIndicatorPolicy.menubarTitle(english: englishMode)
        button.toolTip = ModeIndicatorPolicy.menubarTooltip(english: englishMode)
    }

    @objc private func menubarClicked() {
        toggleMode()
    }

    // MARK: - Floating status window

    private func ensurePanel() -> ModeIndicatorPanel {
        if let panel { return panel }
        let p = ModeIndicatorPanel()
        p.content.onClick = { [weak self] in self?.toggleMode() }
        p.content.onRightClick = { [weak self] in self?.showContextMenu() }
        p.content.onDragEnd = { [weak self] origin in self?.dragEnded(at: origin) }
        p.content.onHoverChanged = { [weak self] inside in self?.hoverChanged(inside) }
        panel = p
        return p
    }

    private func updateFloating(visible: Bool) {
        guard visible else {
            cancelIdleWork()
            isHovered = false
            panel?.orderOut(nil)
            return
        }
        let p = ensurePanel()
        p.update(text: ModeIndicatorPolicy.floatingTitle(english: englishMode),
                 appearance: YabomishPrefs.resolvedAppearance)
        positionFloatingPanel(p)
        if !p.isVisible {
            p.alphaValue = ModeIndicatorPolicy.activeAlpha
            p.orderFront(nil)
            scheduleIdleWork()
        }
    }

    private func positionFloatingPanel(_ p: ModeIndicatorPanel) {
        guard let screen = targetScreen(for: p.frame.size) else { return }
        let saved = YabomishPrefs.modeIndicatorOrigin
        let origin = saved.map {
            ModeIndicatorPolicy.clampFloatingOrigin($0, size: p.frame.size, visibleFrame: screen.visibleFrame)
        } ?? ModeIndicatorPolicy.defaultFloatingOrigin(size: p.frame.size, visibleFrame: screen.visibleFrame)
        p.setFrameOrigin(origin)
    }

    private func targetScreen(for size: NSSize) -> NSScreen? {
        if let saved = YabomishPrefs.modeIndicatorOrigin {
            let center = NSPoint(x: saved.x + size.width / 2, y: saved.y + size.height / 2)
            if let s = NSScreen.screens.first(where: { $0.frame.contains(center) }) { return s }
        }
        if let mouseScreen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) {
            return mouseScreen
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func dragEnded(at origin: NSPoint) {
        guard let p = panel else { return }
        let center = NSPoint(x: origin.x + p.frame.width / 2, y: origin.y + p.frame.height / 2)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(center) })
            ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }
        let clamped = ModeIndicatorPolicy.clampFloatingOrigin(origin, size: p.frame.size,
                                                              visibleFrame: screen.visibleFrame)
        p.setFrameOrigin(clamped)
        YabomishPrefs.modeIndicatorOrigin = clamped
        noteActivity()
    }

    private func hoverChanged(_ inside: Bool) {
        guard inside != isHovered else { return }
        isHovered = inside
        guard let panel, panel.isVisible else { return }
        if inside {
            cancelIdleWork()
            animateAlpha(ModeIndicatorPolicy.activeAlpha)
        } else {
            scheduleIdleWork()
        }
    }

    private func scheduleIdleWork() {
        cancelIdleWork()
        guard !isHovered, panel?.isVisible == true else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isHovered, self.panel?.isVisible == true else { return }
            self.animateAlpha(ModeIndicatorPolicy.idleAlpha)
        }
        idleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + ModeIndicatorPolicy.idleDelay, execute: work)
    }

    private func cancelIdleWork() {
        idleWork?.cancel()
        idleWork = nil
    }

    private func animateAlpha(_ value: CGFloat) {
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            panel.animator().alphaValue = value
        }
    }

    @objc private func contextToggle() { toggleMode() }

    @objc private func contextResetPosition() {
        YabomishPrefs.modeIndicatorOrigin = nil
        if let panel, panel.isVisible { positionFloatingPanel(panel) }
        noteActivity()
    }

    @objc private func contextTurnOff() {
        let current = YabomishPrefs.modeIndicatorStyle
        YabomishPrefs.modeIndicatorStyle = ModeIndicatorPolicy.combinedStyle(
            menubar: ModeIndicatorPolicy.showsMenubar(style: current),
            floating: false
        )
        YabomishPrefs.postPrefsChanged()
        refresh()
    }

    private func showContextMenu() {
        let menu = NSMenu()
        let toggle = NSMenuItem(title: "切換中／英", action: #selector(contextToggle), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)
        menu.addItem(.separator())
        let reset = NSMenuItem(title: "重設位置到右下角", action: #selector(contextResetPosition), keyEquivalent: "")
        reset.target = self
        menu.addItem(reset)
        let off = NSMenuItem(title: "關閉常駐狀態窗", action: #selector(contextTurnOff), keyEquivalent: "")
        off.target = self
        menu.addItem(off)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    // MARK: - Mode toggle

    private func toggleMode() {
        guard let session = YabomishInputController.activeSession else { return }
        session.toggleEnglishModeAndIcon()
        noteActivity()
    }

    private static func isYabomishInputSourceSelected() -> Bool {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.yabomishim.inputmethod.YabomishIM"
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else {
            return false
        }
        let id = Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
        return ModeIndicatorPolicy.isYabomishInputSourceID(id, bundleID: bundleID)
    }
}
