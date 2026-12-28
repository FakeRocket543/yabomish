import Cocoa
import QuartzCore

/// Custom candidate panel replacing buggy IMKCandidates.
/// Supports two modes:
///   - "cursor": vertical list near cursor (original)
///   - "fixed": horizontal bar above Dock, semi-transparent, draggable, right-click menu
final class CandidatePanel: NSPanel {
    static let shared = CandidatePanel()

    /// 拇指提示：依「最後輸入碼的手別」顯示對側角落色點，提醒用對側拇指按 Space。
    /// 僅組字中（composing 非空）且候選窗顯示時才出現；nil 表示停用/無手別。
    enum ThumbSide { case left, right }
    var thumbHintSide: ThumbSide? = nil {
        didSet { updateThumbHintDots() }
    }
    /// 左下（左手拇指色）／右下（右手拇指色）色點容器；同一時間只顯示一顆——
    /// 「這次該按的那側」，對側不渲染（一亮一暗對比太小，等於沒提示）。
    private var thumbHintDots: [ThumbSide: NSView] = [:]

    /// 是否顯示拇指提示（pref 開＋有手別＋組字中＋模式閘門通過）。
    /// 模式閘門：spaceThumbHintMode == "cursor"（預設）時僅隨游標模式顯示，
    /// "always" 則 fixed/fallbackFixed 也顯示。
    private var thumbHintActive: Bool {
        guard YabomishPrefs.spaceThumbHint,
              thumbHintSide != nil,
              !composingText.isEmpty else { return false }
        if isFixedMode { return YabomishPrefs.spaceThumbHintMode == "always" }
        return true
    }

    /// 色點要占的底部保留條帶高度：點徑＋上下各 4pt。啟用時把候選列往上推，
    /// 點落在條帶內不再壓到最後一列候選字（直排模式左下點曾蓋到「0」標籤）。
    private var thumbHintGutter: CGFloat {
        thumbHintActive ? YabomishPrefs.spaceThumbHintSize + 8 : 0
    }

    // MARK: - Font & attribute caches

    private static var fontCache: [CGFloat: NSFont] = [:]
    private static var monoFontCache: [CGFloat: NSFont] = [:]
    private static var styledFontCache: [String: NSFont] = [:]

    private static let hcShadow: NSShadow = {
        let s = NSShadow()
        s.shadowColor = .black.withAlphaComponent(0.6)
        s.shadowBlurRadius = 2
        s.shadowOffset = NSSize(width: 0, height: -1)
        return s
    }()

    private static func cachedFont(size: CGFloat) -> NSFont {
        if let f = fontCache[size] { return f }
        let f = NSFont.systemFont(ofSize: size)
        fontCache[size] = f
        return f
    }

    private static func cachedMonoFont(size: CGFloat) -> NSFont {
        if let f = monoFontCache[size] { return f }
        let f = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        monoFontCache[size] = f
        return f
    }

    /// 個性化字體（toastFontStyle 驅動）——圓體/明體/黑體；style=="system" 不該走到這裡
    private static func cachedStyledFont(style: String, size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let key = "\(style)|\(size)|\(weight.rawValue)"
        if let f = styledFontCache[key] { return f }
        let f = TextStyle.font(style: style, size: size, weight: weight)
        styledFontCache[key] = f
        return f
    }

    private static var namedFontCache: [String: NSFont] = [:]
    /// 指名字體快取（英文候選字型開放）；字體名不存在時回落系統字，不炸面板。
    private static func cachedNamedFont(name: String, size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let key = "\(name)|\(size)|\(weight.rawValue)"
        if let f = namedFontCache[key] { return f }
        let f: NSFont
        if let named = NSFont(name: name, size: size) {
            f = weight == .bold ? NSFontManager.shared.convert(named, toHaveTrait: .boldFontMask) : named
        } else {
            f = weight == .bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
        }
        namedFontCache[key] = f
        return f
    }

    /// 使用者明確設過字色才回傳自訂色；否則 nil（走 .labelColor 深淺自適應）。
    /// 預設值 "#FFFFFF" 是 HUD 深色底專用色，直接套用到候選窗會在淺色模式隱形。
    private static func candidateTextColor() -> NSColor? {
        guard YabomishPrefs.defaults.object(forKey: "toastTextColor") != nil else { return nil }
        return TextStyle.color(YabomishPrefs.toastTextColor, fallback: .labelColor)
    }

    private var cachedFixedFont: NSFont?
    private var cachedHC: Bool?
    private var cachedStyleSig: String?
    private var cachedNormalAttrs: [NSAttributedString.Key: Any]?
    private var cachedHighlightAttrs: [NSAttributedString.Key: Any]?

    private var lastA11yNotify: TimeInterval = 0
    private var prefsChangedToken: (any NSObjectProtocol)?
    private var dragCursorPushed = false
    private var hoverCursorPushed = false

    // MARK: - Shared state

    private var candidates: [String] = []
    private var selKeys: [Character] = []
    /// 目前反白的候選索引；nil = 不反白（純聯想顯示且使用者關閉預選）。
    private var highlightIndex: Int? = 0
    private let pageSize = 9
    private var showGeneration = 0
    var onCandidateSelected: ((String) -> Void)?

    // MARK: - Cursor-mode views

    private let stackView = NSStackView()
    private var labels: [OutlinedLabel] = []
    private var pageIndicator: NSTextField!

    private var stackConstraints: [NSLayoutConstraint] = []
    private var fixedConstraints: [NSLayoutConstraint] = []
    /// fixedLabel 垂直置中約束；拇指提示條帶啟用時改 constant 上移文字
    private var fixedCenterYConstraint: NSLayoutConstraint?

    /// 視覺背景層：材質/玻璃/純色，壓在內容之下；透明度只作用於它，文字不透明。
    private var backdrop: NSView?

    // MARK: - Fixed-mode views

    private let fixedLabel = OutlinedLabel(labelWithString: "")
    private var dragOffset: NSPoint = .zero
    /// mouseDown 時的窗框 Y——mouseUp 比對用,分辨真拖曳與純點擊。
    private var dragStartY: CGFloat = 0
    private var composingText = ""
    var targetScreen: NSScreen?
    var modeTag: String = ""  // 當前模式標籤（非 "繁中" 時顯示）

    // 固定模式點擊命中範圍：rebuildFixedLabel 逐段量測候選字寬度，
    // 記下每個候選字在整行文字中的 x 區間；mouseDown 依此精確點選，
    // 不再誤送第一個候選字
    private struct FixedHitRange {
        let candIdx: Int
        let start: CGFloat  // 相對整行文字原點的 x 起點
        let width: CGFloat
    }
    private struct FixedHitRect {
        let candIdx: Int
        let rect: NSRect  // contentView 座標（左下原點）
    }
    private var fixedTextLayout: (textWidth: CGFloat, ranges: [FixedHitRange])?
    private var fixedHitRects: [FixedHitRect] = []

    /// 英文模式可逐次覆寫定位(show() 參數帶入);nil=讀全局,中文行為零變動
    var fixedOverride: Bool? = nil
    private var isFixed: Bool { fixedOverride ?? (YabomishPrefs.panelPosition == "fixed") }
    private var effectiveScreen: NSScreen { targetScreen ?? NSScreen.main ?? NSScreen.screens[0] }

    // MARK: - Init

    private init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        self.level = .popUpMenu
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isMovableByWindowBackground = false
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        self.appearance = YabomishPrefs.resolvedAppearance

        // 偏好變更即時套用（偏好設定 app 廣播 prefsChanged）：
        // 外觀之外，字體/字色/描邊/視覺效果/固定窗背景透明度也一併重畫——
        // 固定窗常駐顯示，不能等下次組字才生效。
        prefsChangedToken = DistributedNotificationCenter.default().addObserver(
            forName: .init("com.yabomish.prefsChanged"), object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.appearance = YabomishPrefs.resolvedAppearance
            guard self.isVisible, !self.candidates.isEmpty else { return }
            self.updateThumbHintDots()      // 先決定 gutter，再重建內容讓尺寸含保留條帶
            self.applySurface(fixed: self.isFixedMode)
            self.rebuildCurrentMode()
        }

        // 容器＋背景層疊構：內容（stackView/fixedLabel）直接釘在 contentView，
        // 視覺背景是獨立 backdrop 子視圖壓在最底——
        // 透明度只作用於背景層，文字永遠保持不透明。
        self.contentView = NSView()

        // --- Cursor-mode setup (original) ---
        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 1
        stackView.edgeInsets = NSEdgeInsets(top: 4, left: 6, bottom: 4, right: 6)
        contentView!.addSubview(stackView)
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackConstraints = [
            stackView.topAnchor.constraint(equalTo: contentView!.topAnchor),
            stackView.leadingAnchor.constraint(equalTo: contentView!.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: contentView!.trailingAnchor),
            stackView.bottomAnchor.constraint(equalTo: contentView!.bottomAnchor),
        ]
        NSLayoutConstraint.activate(stackConstraints)
        applySurface(fixed: false)


        for _ in 0..<pageSize {
            let label = OutlinedLabel(labelWithString: "")
            label.font = Self.cachedMonoFont(size: YabomishPrefs.fontSize)
            label.isBordered = false
            label.isEditable = false
            label.wantsLayer = true
            label.layer?.cornerRadius = 3
            label.setContentHuggingPriority(.defaultLow, for: .horizontal)
            label.lineBreakMode = .byTruncatingTail
            label.maximumNumberOfLines = 1
            stackView.addArrangedSubview(label)
            labels.append(label)
        }

        pageIndicator = NSTextField(labelWithString: "")
        pageIndicator.font = Self.cachedFont(size: 11)
        pageIndicator.isBordered = false
        pageIndicator.isEditable = false
        pageIndicator.isHidden = true
        stackView.addArrangedSubview(pageIndicator)

        // --- Fixed-mode setup ---
        fixedLabel.font = Self.cachedFont(size: YabomishPrefs.fixedFontSize)
        fixedLabel.textColor = .labelColor
        fixedLabel.alignment = .center
        fixedLabel.isBordered = false
        fixedLabel.isEditable = false
        fixedLabel.translatesAutoresizingMaskIntoConstraints = false
        fixedLabel.isHidden = true
        contentView!.addSubview(fixedLabel)
        // 這組 constraint 只在固定模式時啟用 — 隱藏中的 fixedLabel 若保留
        // leading/trailing constraint，其殘留文字寬度會撐住視窗，
        // 讓游標模式的選字窗無法縮小
        fixedConstraints = [
            fixedLabel.leadingAnchor.constraint(equalTo: contentView!.leadingAnchor, constant: 12),
            fixedLabel.trailingAnchor.constraint(equalTo: contentView!.trailingAnchor, constant: -12),
        ]
        // centerY 單獨存起來——拇指提示條帶啟用時把文字上移半個條帶高
        fixedCenterYConstraint = fixedLabel.centerYAnchor.constraint(equalTo: contentView!.centerYAnchor)
        fixedConstraints.append(fixedCenterYConstraint!)
        NSLayoutConstraint.activate(fixedConstraints)

        // Hover cursor for fixed mode
        let tracking = NSTrackingArea(rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil)
        contentView!.addTrackingArea(tracking)

        // Screen change observer
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )

        setupAccessibility()
    }

    deinit {
        if let token = prefsChangedToken {
            DistributedNotificationCenter.default().removeObserver(token)
        }
    }

    // MARK: - Accessibility

    private func setupAccessibility() {
        // 視窗層級
        self.setAccessibilityLabel("選字窗")
        self.setAccessibilityRole(.window)
        self.setAccessibilityHelp("使用數字鍵 1-9 選擇候選字，空白鍵送出目前字詞")

        // 堆疊視圖（游標模式）
        stackView.setAccessibilityLabel("候選字列表")
        stackView.setAccessibilityRole(.list)

        // 固定模式標籤
        fixedLabel.setAccessibilityLabel("候選字列")
        fixedLabel.setAccessibilityRole(.staticText)
    }

    private func throttledA11yNotify() {
        let now = CACurrentMediaTime()
        guard now - lastA11yNotify >= 0.016 else { return }
        lastA11yNotify = now
        NSAccessibility.post(element: self, notification: .valueChanged)
        // Announce current highlighted candidate for VoiceOver
        if let hi = highlightIndex, hi < candidates.count {
            let idx = hi - pageStart + 1
            let text = "第\(idx)，\(candidates[hi])"
            NSAccessibility.post(element: self,
                                 notification: .announcementRequested,
                                 userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
    }

    private var useReducedMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    @objc private func screenParametersChanged() {
        if isFixed && isVisible { repositionFixed() }
    }

    // MARK: - Thread safety

    private func onMain(_ block: @escaping () -> Void) {
        if Thread.isMainThread { block() } else { DispatchQueue.main.async(execute: block) }
    }

    // MARK: - Public API

    /// When true, cursor mode falls back to fixed-mode display (incompatible apps)
    var fallbackFixed = false

    func show(candidates: [String], selKeys: [Character], at origin: NSPoint, composing: String = "",
              preselectFirst: Bool = true, fixedOverride: Bool? = nil) {
        onMain {
            guard !candidates.isEmpty else { self.hide(); return }
            self.fixedOverride = fixedOverride
            self.showGeneration += 1
            self.candidates = candidates
            self.selKeys = selKeys
            self.highlightIndex = preselectFirst ? 0 : nil
            self.composingText = composing
            self.updateThumbHintDots()

            if self.isFixed || self.fallbackFixed {
                self.showFixed()
            } else {
                self.showCursor(at: origin)
            }
        }
    }

    /// Show a one-line guide message in the fixed-mode panel
    func showGuide(_ message: String) {
        onMain {
            self.fixedOverride = nil  // 提示訊息固定版面,不吃前一輪候選窗的定位 override
            self.showGeneration += 1
            self.candidates = []
            self.switchToFixedLayout()
            self.fixedLabel.stringValue = message
            self.fixedLabel.font = Self.cachedFont(size: 14)
            self.fixedLabel.textColor = .secondaryLabelColor
            self.fixedLabel.sizeToFit()
            // 提示訊息非候選字列，清空命中範圍避免誤觸點選
            self.fixedTextLayout = nil
            self.fixedHitRects = []
            self.repositionFixed()
            self.alphaValue = 0.9
            self.orderFront(nil)
        }
    }

    func hide() {
        onMain {
            let gen = self.showGeneration
            if (self.isFixed || self.fallbackFixed) && self.isVisible {
                if self.useReducedMotion {
                    self.alphaValue = 0
                    self.orderOut(nil)
                } else {
                    NSAnimationContext.runAnimationGroup({ ctx in
                        ctx.duration = 0.12
                        self.animator().alphaValue = 0
                    }, completionHandler: {
                        // 只有在沒被重新 show 的情況下才關閉
                        guard self.showGeneration == gen else { return }
                        self.orderOut(nil)
                    })
                }
            } else {
                self.orderOut(nil)
            }
            self.candidates = []
            self.composingText = ""
            self.updateThumbHintDots()
            self.fixedTextLayout = nil
            self.fixedHitRects = []
            self.fixedOverride = nil  // 淡出判斷已讀完 isFixed;收掉免得 showGuide/prefsChanged 重建吃殘影
        }
    }

    /// 拇指色點：只顯示「這次該按的那側」——左手碼→右下（右手拇指色）、
    /// 右手碼→左下（左手拇指色）。對側不顯示：一亮一暗對比太小等於沒提示。
    /// pref 關／無手別／非組字／模式閘門不通過時移除並收回保留條帶。
    private func updateThumbHintDots() {
        guard let host = contentView else { return }
        for (_, d) in thumbHintDots { d.removeFromSuperview() }
        thumbHintDots.removeAll()

        // 先調版面（gutter），讓隨後的 fittingSize/intrinsicContentSize 已含條帶
        applyThumbHintLayout()
        guard thumbHintActive, let side = thumbHintSide else { return }

        let d = YabomishPrefs.spaceThumbHintSize
        let color = TextStyle.color(
            side == .left ? YabomishPrefs.spaceThumbHintLeftColor
                          : YabomishPrefs.spaceThumbHintRightColor,
            fallback: side == .left ? .systemOrange : .systemTeal)
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = d / 2
        dot.layer?.backgroundColor = color.cgColor
        dot.alphaValue = YabomishPrefs.spaceThumbHintOpacity
        dot.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(dot)
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: d),
            dot.heightAnchor.constraint(equalToConstant: d),
            dot.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -4),
            side == .right
                ? dot.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -8)
                : dot.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 8),
        ])
        thumbHintDots[side] = dot
    }

    /// 依 thumbHintActive 把候選內容往上抬出點的條帶：
    /// 游標模式用 stackView bottom inset；固定模式把 fixedLabel 上移半個條帶
    /// （高度在 rebuildFixedLabel 另行加上 thumbHintGutter）。
    private func applyThumbHintLayout() {
        let g = thumbHintGutter
        var insets = stackView.edgeInsets
        insets.bottom = 4 + g
        stackView.edgeInsets = insets
        fixedCenterYConstraint?.constant = -g / 2
    }

    func selectByKey(_ c: Character) -> String? {
        guard let idx = selKeys.firstIndex(of: c) else { return nil }
        let i = selKeys.distance(from: selKeys.startIndex, to: idx)
        let actual = pageStart + i
        guard actual < candidates.count else { return nil }
        return candidates[actual]
    }

    func pageDown() {
        onMain {
            let newStart = self.pageStart + self.pageSize
            if newStart < self.candidates.count {
                self.highlightIndex = newStart
                self.rebuildCurrentMode()
            }
        }
    }

    func pageUp() {
        onMain {
            self.highlightIndex = max(0, self.pageStart - self.pageSize)
            self.rebuildCurrentMode()
        }
    }

    func moveUp() {
        onMain {
            switch self.highlightIndex {
            case .none:
                // 未反白時按方向鍵：從第一個候選開始導航
                self.highlightIndex = 0
                self.rebuildCurrentMode()
            case .some(let i) where i > 0:
                self.highlightIndex = i - 1
                self.rebuildCurrentMode()
            default:
                break
            }
        }
    }

    func moveDown() {
        onMain {
            switch self.highlightIndex {
            case .none:
                self.highlightIndex = 0
                self.rebuildCurrentMode()
            case .some(let i) where i < self.candidates.count - 1:
                self.highlightIndex = i + 1
                self.rebuildCurrentMode()
            default:
                break
            }
        }
    }

    /// Navigate prev/next — works for both vertical (up/down) and horizontal (left/right)
    func movePrev() { moveUp() }
    func moveNext() { moveDown() }

    var isFixedMode: Bool { isFixed || fallbackFixed }

    func selectedCandidate() -> String? {
        guard let hi = highlightIndex, hi < candidates.count else { return nil }
        return candidates[hi]
    }

    var isVisible_: Bool { isVisible }

    private var pageStart: Int { ((highlightIndex ?? 0) / pageSize) * pageSize }

    private func keyLabel(_ c: Character) -> String {
        String(c)
    }

    private func rebuildCurrentMode() {
        if isFixed || fallbackFixed { rebuildFixedLabel() } else { rebuildLabels() }
    }

    // MARK: - Cursor mode (vertical or horizontal layout)

    private var cursorIsHorizontal: Bool { YabomishPrefs.cursorHorizontal }

    /// 英文候選內容旗標——控制器送英文聯想/英文 AFM 時立起，中文路徑落下。
    private var englishContentActive = false

    /// 由控制器依內容語言呼叫；狀態翻轉時即時重建（字體/色/透明度立即生效）。
    func setEnglishContent(_ on: Bool) {
        guard englishContentActive != on else { return }
        englishContentActive = on
        rebuildLabels()
        rebuildFixedLabel()
    }

    /// 英文覆寫生效條件：內容是英文 且 使用者解鎖中英樣式。
    private var englishStyleOn: Bool {
        englishContentActive && !YabomishPrefs.englishStyleLinked
    }

    /// 字體覆寫：英文覆寫且 engFontName 非空 → 指名字體；否則回傳 base（原 toastFontStyle 邏輯產物）。
    private func applyingEnglishFont(base: NSFont, size: CGFloat, weight: NSFont.Weight) -> NSFont {
        guard englishStyleOn, !YabomishPrefs.engFontName.isEmpty else { return base }
        return Self.cachedNamedFont(name: YabomishPrefs.engFontName, size: size, weight: weight)
    }

    /// 字色解析：英文覆寫且 engTextColor 非空 → 該色；否則沿用中文候選色邏輯（含未設色回 nil 自適應）。
    private func resolveTextColor() -> NSColor? {
        if englishStyleOn, !YabomishPrefs.engTextColor.isEmpty {
            return TextStyle.color(YabomishPrefs.engTextColor, fallback: .labelColor)
        }
        return Self.candidateTextColor()
    }

    private func showCursor(at origin: NSPoint) {
        switchToCursorLayout()
        rebuildLabels()
        positionWindow(at: origin)
        orderFront(nil)
    }

    /// 依 (模式, visualEffects) 重建背景層：
    /// none→純色不透明、full+macOS26→玻璃、其餘→原材質。
    /// fixedAlpha 只套在背景層——窗體可幽靈化，文字永遠不透明。
    private func applySurface(fixed: Bool) {
        guard let host = contentView else { return }
        backdrop?.removeFromSuperview()
        let bg: NSView
        if YabomishPrefs.visualEffects == "none" {
            let v = FlatBackdropView()
            v.radius = fixed ? 8 : 6
            bg = v
        } else if #available(macOS 26.0, *), YabomishPrefs.visualEffects == "full" {
            let g = NSGlassEffectView()
            g.cornerRadius = fixed ? 8 : 6
            bg = g
        } else {
            let v = NSVisualEffectView()
            v.material = fixed ? .hudWindow : .popover
            v.state = .active
            v.wantsLayer = true
            v.layer?.cornerRadius = fixed ? 8 : 6
            bg = v
        }
        bg.translatesAutoresizingMaskIntoConstraints = false
        let engAlpha = englishStyleOn ? YabomishPrefs.engPanelAlpha : 0
        bg.alphaValue = fixed ? (engAlpha > 0 ? engAlpha : YabomishPrefs.fixedAlpha) : 1.0
        host.addSubview(bg, positioned: .below, relativeTo: nil)
        NSLayoutConstraint.activate([
            bg.topAnchor.constraint(equalTo: host.topAnchor),
            bg.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            bg.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            bg.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        backdrop = bg
    }

    private func switchToCursorLayout() {
        stackView.isHidden = false
        fixedLabel.isHidden = true
        // Update orientation based on preference
        stackView.orientation = cursorIsHorizontal ? .horizontal : .vertical
        stackView.alignment = cursorIsHorizontal ? .centerY : .leading
        stackView.spacing = cursorIsHorizontal ? 4 : 1
        NSLayoutConstraint.deactivate(fixedConstraints)
        NSLayoutConstraint.activate(stackConstraints)
        alphaValue = 1.0
        applySurface(fixed: false)
    }

    private func rebuildLabels() {
        let fontSize = YabomishPrefs.fontSize
        let hc = YabomishPrefs.highContrast
        let start = pageStart
        let end = min(start + pageSize, candidates.count)
        let horizontal = cursorIsHorizontal
        // 個性化（toastFontStyle/toastTextColor/toastStroke 與 HUD 共用）：
        // hc 維持粗體系統字；system 風格保留 mono 對齊；自訂色僅在明確設定時套用。
        let fontStyle = YabomishPrefs.toastFontStyle
        let customColor = resolveTextColor()
        let strokeOn = YabomishPrefs.toastStroke

        for i in 0..<pageSize {
            let label = labels[i]
            let baseFont = fontStyle == "system"
                ? (hc ? NSFont.boldSystemFont(ofSize: fontSize) : Self.cachedMonoFont(size: fontSize))
                : Self.cachedStyledFont(style: fontStyle, size: fontSize, weight: hc ? .bold : .regular)
            label.font = applyingEnglishFont(base: baseFont, size: fontSize, weight: hc ? .bold : .regular)
            label.shadow = hc ? Self.hcShadow : nil
            if start + i < end {
                let candIdx = start + i
                let keyChar = i < selKeys.count ? keyLabel(selKeys[i]) : " "
                // 選鍵與內容空一格——英文黏字尤甚(「0try this」)，中文全形字間隙也更好讀
                let text = "\(keyChar) \(candidates[candIdx])"
                label.setAccessibilityLabel("第\(i + 1)，\(candidates[candIdx])")
                label.isHidden = false
                if candIdx == highlightIndex {
                    // 反白列保留系統選取色——自訂色撞 accent 底會糊
                    label.stringValue = text
                    label.drawsBackground = true
                    label.backgroundColor = NSColor.selectedContentBackgroundColor
                    label.textColor = .selectedMenuItemTextColor
                } else {
                    label.drawsBackground = false
                    label.backgroundColor = .clear
                    // 選鍵次要色：取候選色降 alpha（自訂字色時同色系變淡不撞色，深淺模式自適應）；
                    // 反白列維持選取色統一不拆段。兩段 attributed 取代單色 stringValue 路徑。
                    let rowFont = label.font ?? NSFont.systemFont(ofSize: fontSize)
                    let candColor = customColor ?? NSColor.labelColor
                    var keyAttrs: [NSAttributedString.Key: Any] = [
                        .font: rowFont, .foregroundColor: candColor.withAlphaComponent(0.55)]
                    var candAttrs: [NSAttributedString.Key: Any] = [
                        .font: rowFont, .foregroundColor: candColor]
                    if strokeOn {
                        // 字幕式描邊（負 strokeWidth＝填色＋外框並存），同 HUD 手法
                        let strokeAttrs: [NSAttributedString.Key: Any] = [
                            .strokeColor: TextStyle.color(YabomishPrefs.toastStrokeColor, fallback: .black),
                            .strokeWidth: TextStyle.strokePercent(px: YabomishPrefs.toastStrokeWidth, fontSize: fontSize),
                        ]
                        keyAttrs.merge(strokeAttrs) { _, new in new }
                        candAttrs.merge(strokeAttrs) { _, new in new }
                    }
                    let composed = NSMutableAttributedString()
                    composed.append(NSAttributedString(string: "\(keyChar) ", attributes: keyAttrs))
                    composed.append(NSAttributedString(string: candidates[candIdx], attributes: candAttrs))
                    label.attributedStringValue = composed
                }
                // Horizontal mode: add horizontal padding to each label
                if horizontal {
                    label.setContentHuggingPriority(.required, for: .horizontal)
                } else {
                    label.setContentHuggingPriority(.defaultLow, for: .horizontal)
                }
            } else {
                label.isHidden = true
            }
        }

        let totalPages = (candidates.count + pageSize - 1) / pageSize
        if totalPages > 1 {
            let currentPage = pageStart / pageSize + 1
            pageIndicator.stringValue = horizontal ? "◀\(currentPage)/\(totalPages)▶" : "  \(currentPage)/\(totalPages)"
            pageIndicator.textColor = .secondaryLabelColor
            pageIndicator.isHidden = false
        } else {
            pageIndicator.isHidden = true
        }

        layoutIfNeeded()
        let size = stackView.fittingSize
        if horizontal {
            let screen = effectiveScreen
            let maxW = screen.frame.width * 0.8
            setContentSize(NSSize(width: min(size.width + 16, maxW), height: max(size.height, 28)))
        } else {
            let maxW: CGFloat = 360
            setContentSize(NSSize(width: min(max(size.width + 12, 80), maxW), height: size.height))
        }
        throttledA11yNotify()

        if let elem = backdrop ?? contentView {
            NSAccessibility.post(element: elem, notification: .valueChanged)
        }
    }

    private func positionWindow(at origin: NSPoint) {
        let screen = effectiveScreen
        var pt = origin
        pt.y -= (self.frame.height + 4)
        // 底部溢出：翻到游標上方
        if pt.y < screen.visibleFrame.minY { pt.y = origin.y + 20 }
        // 右邊界
        if pt.x + frame.width > screen.visibleFrame.maxX {
            pt.x = screen.visibleFrame.maxX - frame.width
        }
        // 左邊界
        if pt.x < screen.visibleFrame.minX {
            pt.x = screen.visibleFrame.minX
        }
        setFrameOrigin(pt)
    }

    // MARK: - Fixed mode (horizontal bar above Dock)

    private func showFixed() {
        let wasVisible = isVisible
        switchToFixedLayout()
        rebuildFixedLabel()
        repositionFixed()
        // alpha 語意已分層：視窗固定 1.0（文字不透明），幽靈感由背景層的
        // alphaValue=fixedAlpha 承擔。顯示動畫改淡整窗進場。
        if !wasVisible {
            if useReducedMotion {
                alphaValue = 1.0
                orderFront(nil)
            } else {
                alphaValue = 0
                orderFront(nil)
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.12
                    self.animator().alphaValue = 1.0
                })
            }
        } else {
            // 取消進行中的淡出動畫，確保 alpha 正確
            NSAnimationContext.beginGrouping()
            NSAnimationContext.current.duration = 0
            animator().alphaValue = 1.0
            NSAnimationContext.endGrouping()
            orderFront(nil)
        }
    }

    private func switchToFixedLayout() {
        NSLayoutConstraint.deactivate(stackConstraints)
        NSLayoutConstraint.activate(fixedConstraints)
        stackView.isHidden = true
        fixedLabel.isHidden = false
        applySurface(fixed: true)
    }

    private func rebuildFixedLabel() {
        let start = pageStart
        let end = min(start + pageSize, candidates.count)
        let sep = "  "
        let fontSize = YabomishPrefs.fixedFontSize
        // 個性化（與 HUD 共用 toast* 偏好）：system 保留原字體，自訂風格走共享解析
        let fontStyle = YabomishPrefs.toastFontStyle
        let baseFont = fontStyle == "system"
            ? Self.cachedFont(size: fontSize)
            : Self.cachedStyledFont(style: fontStyle, size: fontSize, weight: .regular)
        let font = applyingEnglishFont(base: baseFont, size: fontSize, weight: .regular)
        fixedLabel.font = font
        let customColor = resolveTextColor()
        let strokeOn = YabomishPrefs.toastStroke
        let styleSig = "\(fontStyle)|\(YabomishPrefs.toastTextColor)|\(strokeOn)|\(YabomishPrefs.toastStrokeColor)|\(YabomishPrefs.toastStrokeWidth)|eng\(englishContentActive ? 1 : 0)\(YabomishPrefs.englishStyleLinked ? 1 : 0)\(YabomishPrefs.engFontName)\(YabomishPrefs.engTextColor)"

        if cachedFixedFont !== font || cachedHC != YabomishPrefs.highContrast || cachedStyleSig != styleSig {
            cachedFixedFont = font
            let hc = YabomishPrefs.highContrast
            cachedHC = hc
            cachedStyleSig = styleSig
            let baseBold = hc
                ? (fontStyle == "system"
                    ? NSFont.boldSystemFont(ofSize: fontSize)
                    : Self.cachedStyledFont(style: fontStyle, size: fontSize, weight: .bold))
                : font
            let boldFont = hc
                ? applyingEnglishFont(base: baseBold, size: fontSize, weight: .bold)
                : baseBold
            var normal: [NSAttributedString.Key: Any] = [.font: boldFont,
                                                       .foregroundColor: customColor ?? NSColor.labelColor]
            if hc { normal[.shadow] = Self.hcShadow }
            if strokeOn {
                normal[.strokeColor] = TextStyle.color(YabomishPrefs.toastStrokeColor, fallback: .black)
                normal[.strokeWidth] = TextStyle.strokePercent(px: YabomishPrefs.toastStrokeWidth, fontSize: fontSize)
            }
            cachedNormalAttrs = normal
            cachedHighlightAttrs = [
                .font: boldFont,
                .foregroundColor: NSColor.selectedMenuItemTextColor,
                .backgroundColor: NSColor.selectedContentBackgroundColor,
            ]
        }
        let normalAttrs = cachedNormalAttrs!
        let highlightAttrs = cachedHighlightAttrs!

        let result = NSMutableAttributedString()
        // 逐段量測寬度（與實際 attributed string 相同屬性），
        // 記下每個候選字在整行文字中的 x 區間，供點擊命中測試使用
        var cursorX: CGFloat = 0
        var hitRanges: [FixedHitRange] = []

        if !composingText.isEmpty {
            // 組字字碼大小寫只改中文顯示；英文 engPrefix 保留實際輸入大小寫（englishContentActive）。
            let displayCode = englishContentActive
                ? composingText
                : ComposingCodeDisplay.display(composingText, pref: YabomishPrefs.composingCodeCase)
            let prefix = "[\(displayCode)]" + sep
            result.append(NSAttributedString(string: prefix, attributes: normalAttrs))
            cursorX += NSAttributedString(string: prefix, attributes: normalAttrs).size().width
        }

        for i in start..<end {
            if i > start {
                result.append(NSAttributedString(string: sep, attributes: normalAttrs))
                cursorX += NSAttributedString(string: sep, attributes: normalAttrs).size().width
            }
            let keyIdx = i - start
            let keyChar = keyIdx < selKeys.count ? keyLabel(selKeys[keyIdx]) : " "
            let attrs = (i == highlightIndex) ? highlightAttrs : normalAttrs
            let keyPiece = "\(keyChar) "
            let text = keyPiece + candidates[i]
            // 選鍵次要色：與候選同色降 alpha；反白列維持選取色統一不拆段。
            // 兩段字體相同（僅色異），寬度量測不受分段影響。
            if i != highlightIndex, let base = attrs[.foregroundColor] as? NSColor {
                var keyAttrs = attrs
                keyAttrs[.foregroundColor] = base.withAlphaComponent(0.55)
                result.append(NSAttributedString(string: keyPiece, attributes: keyAttrs))
                result.append(NSAttributedString(string: candidates[i], attributes: attrs))
            } else {
                result.append(NSAttributedString(string: text, attributes: attrs))
            }
            let w = NSAttributedString(string: text, attributes: attrs).size().width
            hitRanges.append(FixedHitRange(candIdx: i, start: cursorX, width: w))
            cursorX += w
        }

        let totalPages = (candidates.count + pageSize - 1) / pageSize
        if totalPages > 1 {
            let currentPage = pageStart / pageSize + 1
            let suffix = sep + "◀ \(currentPage)/\(totalPages) ▶"
            result.append(NSAttributedString(string: suffix, attributes: normalAttrs))
            cursorX += NSAttributedString(string: suffix, attributes: normalAttrs).size().width
        }

        if !modeTag.isEmpty && modeTag != "繁中" {
            let tagFont = Self.cachedFont(size: YabomishPrefs.fixedFontSize * 0.65)
            let tagAttrs: [NSAttributedString.Key: Any] = [
                .font: tagFont, .foregroundColor: NSColor.secondaryLabelColor
            ]
            let suffix = sep + "[\(modeTag)]"
            result.append(NSAttributedString(string: suffix, attributes: tagAttrs))
            cursorX += NSAttributedString(string: suffix, attributes: tagAttrs).size().width
        }

        fixedLabel.attributedStringValue = result
        fixedTextLayout = (textWidth: cursorX, ranges: hitRanges)

        let size = fixedLabel.intrinsicContentSize
        let h = size.height + 8 + thumbHintGutter
        let screen = effectiveScreen
        let maxW = screen.frame.width * 0.85
        setContentSize(NSSize(width: min(size.width + 24, maxW), height: h))

        // 視窗尺寸變更後依新版面重算點擊矩形
        rebuildFixedHitRects()
        throttledA11yNotify()
    }

    /// 把 fixedTextLayout 記錄的 x 區間換算成 contentView 座標的點擊矩形。
    /// 與 fixedConstraints 一致：label 左右各內縮 12pt、垂直置中；
    /// 文字在 label 內為置中對齊，故文字原點 = label 左緣 + (label寬 − 文字寬) / 2。
    /// contentView 座標未翻轉（原點左下），mouseDown 亦以同一座標比較。
    private func rebuildFixedHitRects() {
        fixedHitRects = []
        guard let cv = contentView, let layout = fixedTextLayout,
              layout.textWidth > 0, !layout.ranges.isEmpty else { return }
        let cb = cv.bounds
        let labelH = fixedLabel.intrinsicContentSize.height
        // labelFrame 的 y 要扣掉拇指條帶造成的 centerY 上移（constant = −g/2）
        let labelFrame = NSRect(x: 12, y: (cb.height - labelH) / 2 - thumbHintGutter / 2,
                                width: max(cb.width - 24, 0), height: labelH)
        // 文字寬度超過 label（視窗被 85% 螢幕上限截斷）時，置中對齊的實際
        // 渲染起點與量測公式不符，命中會誤判 — 停用點擊選字，僅留數字鍵／拖曳
        guard layout.textWidth <= labelFrame.width else { return }
        let textX = labelFrame.minX + (labelFrame.width - layout.textWidth) / 2
        // 垂直放寬 ±3pt，使用者不必精準點在文字高度內
        let bandY = labelFrame.minY - 3
        let bandH = labelFrame.height + 6
        for r in layout.ranges {
            fixedHitRects.append(FixedHitRect(
                candIdx: r.candIdx,
                rect: NSRect(x: textX + r.start, y: bandY, width: r.width, height: bandH)))
        }
    }

    /// controller 每輪 show 前餵入的插入點矩形（螢幕座標）;nil=查不到/無效,
    /// 此時碰撞迴避完全不動作,維持家位（對無 IMK 定位的 app 零回歸）。
    var avoidanceCaretRect: NSRect?

    /// ,,RP 歸位或外部需要時,立即依現行偏好重排固定窗。
    func repositionFixedNow() {
        onMain { [weak self] in
            guard let self, self.isFixedMode else { return }
            self.repositionFixed()
        }
    }

    private func repositionFixed() {
        let screen = effectiveScreen
        let dockH = dockBottomHeight(screen: screen)
        let y = screen.frame.minY + dockH + YabomishPrefs.fixedYOffset

        let x: CGFloat
        switch YabomishPrefs.fixedAlignment {
        case "left":   x = screen.frame.minX + 16
        case "right":  x = screen.frame.maxX - frame.width - 16
        default:       x = screen.frame.midX - frame.width / 2
        }
        var origin = NSPoint(x: x, y: y)
        // 底部輸入區碰撞迴避（終端機類貼底輸入行會被固定窗蓋住）
        if let caret = avoidanceCaretRect, caret != .zero {
            if let avoided = FixedAvoidance.resolve(home: origin, frameSize: frame.size,
                                                     caret: caret, mode: YabomishPrefs.fixedAvoidance,
                                                     gap: YabomishPrefs.fixedAvoidanceGap,
                                                     visibleFrame: screen.visibleFrame) {
                origin = avoided
            } else {
                // followCursor: 改走游標定位(保留固定窗外觀與字級,價用 positionWindow 翻轉邏輯)
                positionWindow(at: NSPoint(x: caret.minX, y: caret.minY))
                rebuildFixedHitRects()
                return
            }
        }
        setFrameOrigin(origin)
        // 視窗原點改變不影響 contentView 內部座標，但保險起見一併重算
        rebuildFixedHitRects()
    }

    private func dockBottomHeight(screen: NSScreen) -> CGFloat {
        let diff = screen.visibleFrame.minY - screen.frame.minY
        return max(diff, 0)
    }

    // MARK: - Fixed mode: hover cursor

    override func mouseEntered(with event: NSEvent) {
        // 以 hoverCursorPushed 對稱 push/pop：進出之間 isFixed 可能翻轉
        //（如切換顯示模式），用即時 isFixed 決定 pop 會殘留 openHand 全系統。
        if isFixed && !hoverCursorPushed {
            NSCursor.openHand.push()
            hoverCursorPushed = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        guard hoverCursorPushed else { return }
        hoverCursorPushed = false
        NSCursor.pop()
    }

    // MARK: - Fixed mode: dragging (vertical only)

    override func mouseDown(with event: NSEvent) {
        if isFixedMode {
            // 命中測試：把點擊位置換算到 contentView 座標（左下原點），
            // 只有點在候選字範圍內才送出該候選字；未命中則不做任何事
            //（絕不誤送字）。fallbackFixed（不相容 app 的退回顯示）同樣
            // 走這條路，否則 stackView 已隱藏、點擊會完全沒作用。
            let loc = contentView!.convert(event.locationInWindow, from: nil)
            for hit in fixedHitRects where hit.rect.contains(loc) {
                guard hit.candIdx < candidates.count else { break }
                onCandidateSelected?(candidates[hit.candIdx])
                return
            }
            // 拖曳僅限真正的固定模式：fallbackFixed 的視窗位置由
            // repositionFixed 決定，拖曳寫回 fixedYOffset 偏好毫無意義。
            if isFixed {
                dragOffset = event.locationInWindow
                dragStartY = frame.origin.y
                NSCursor.closedHand.push()
                dragCursorPushed = true
            }
        } else {
            // Cursor mode: check which label was clicked
            let loc = event.locationInWindow
            let viewLoc = contentView!.convert(loc, to: stackView)
            for i in 0..<pageSize {
                let label = labels[i]
                guard !label.isHidden else { continue }
                if label.frame.contains(viewLoc) {
                    let candIdx = pageStart + i
                    guard candIdx < candidates.count else { break }
                    label.layer?.backgroundColor = NSColor.selectedContentBackgroundColor.withAlphaComponent(0.5).cgColor
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        label.layer?.backgroundColor = nil
                    }
                    highlightIndex = candIdx
                    rebuildCurrentMode()
                    onCandidateSelected?(candidates[candIdx])
                    return
                }
            }
            super.mouseDown(with: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard isFixed else { super.mouseDragged(with: event); return }
        let screen = effectiveScreen
        let newY = frame.origin.y + (event.locationInWindow.y - dragOffset.y)
        let clampedY = max(screen.frame.minY, min(newY, screen.frame.maxY - frame.height))
        setFrameOrigin(NSPoint(x: frame.origin.x, y: clampedY))
    }

    override func mouseUp(with event: NSEvent) {
        guard isFixed else { super.mouseUp(with: event); return }
        // 只有真的進入拖曳（mouseDown push 過 closedHand）才 pop 與寫回
        // 偏好 — 點選候選字的 early-return 路徑沒有 push，無條件 pop 會
        // 把 mouseEntered 的 openHand 彈掉，懸停游標靜默失效
        guard dragCursorPushed else { return }
        dragCursorPushed = false
        let screen = effectiveScreen
        NSCursor.pop()
        // 只寫回真正的拖曳位移：純點擊（無位移）不寫——碰撞迴避抬升生效時,
        // 否則誤點空白處會把抬升後位置烘進 fixedYOffset 家位,逐次上漂。
        guard abs(frame.origin.y - dragStartY) > 0.5 else { return }
        let dockH = dockBottomHeight(screen: screen)
        YabomishPrefs.fixedYOffset = frame.origin.y - screen.frame.minY - dockH
        // 手動定位優先於自動化:拖過即關閉碰撞迴避——使用者已明示「我要它在這」,
        // 迴避再搬就是軟體與人打架。恢復路徑:設定頁重新開啟(狀態全在可見偏好鍵,
        // 不做隱藏旗標;,,RP 只管位置歸位,不洗明示的 off)。
        if YabomishPrefs.fixedAvoidance != "off" {
            YabomishPrefs.fixedAvoidance = "off"
            DebugLog.log("YabomishIM: 固定窗拖拉->碰撞迴避已關閉(設定可重開)")
        }
    }

    // MARK: - Fixed mode: right-click context menu

    override func rightMouseDown(with event: NSEvent) {
        // 雙向都能叫出選單：游標模式下右鍵是切進固定模式的唯一
        // 面板內路徑（其餘選項本來就只影響固定模式偏好，無害）。
        let menu = NSMenu()

        // Alignment
        for (title, key) in [("靠左", "left"), ("置中", "center"), ("靠右", "right")] {
            let item = NSMenuItem(title: title, action: #selector(menuSetAlignment(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = key
            if YabomishPrefs.fixedAlignment == key { item.state = .on }
            menu.addItem(item)
        }
        menu.addItem(.separator())

        // Transparency submenu
        let alphaMenu = NSMenu()
        for pct in stride(from: 100, through: 30, by: -10) {
            let item = NSMenuItem(title: "\(pct)%", action: #selector(menuSetAlpha(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = CGFloat(pct) / 100.0
            if abs(YabomishPrefs.fixedAlpha - CGFloat(pct) / 100.0) < 0.05 { item.state = .on }
            alphaMenu.addItem(item)
        }
        let alphaItem = NSMenuItem(title: "透明度", action: nil, keyEquivalent: "")
        alphaItem.submenu = alphaMenu
        menu.addItem(alphaItem)

        menu.addItem(.separator())

        // Font size submenu
        let fontMenu = NSMenu()
        for size in stride(from: 14, through: 48, by: 2) {
            let item = NSMenuItem(title: "\(size)pt", action: #selector(menuSetFontSize(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = CGFloat(size)
            // 勾選依當下模式對應的鍵——cursor 用 fontSize、fixed 用 fixedFontSize,
            // 否則 cursor 模式勾的是一個沒在用的值
            let activeSize = isFixedMode ? YabomishPrefs.fixedFontSize : YabomishPrefs.fontSize
            if abs(activeSize - CGFloat(size)) < 1 { item.state = .on }
            fontMenu.addItem(item)
        }
        let fontItem = NSMenuItem(title: "字體大小", action: nil, keyEquivalent: "")
        fontItem.submenu = fontMenu
        menu.addItem(fontItem)

        menu.addItem(.separator())

        // Mode toggle
        let toggleTitle = isFixed ? "切換到游標跟隨" : "切換到固定位置"
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(menuToggleMode), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        NSMenu.popUpContextMenu(menu, with: event, for: contentView!)
    }

    @objc private func menuSetAlignment(_ sender: NSMenuItem) {
        guard let alignment = sender.representedObject as? String else { return }
        YabomishPrefs.fixedAlignment = alignment
        if isFixed { repositionFixed() }
    }

    @objc private func menuSetAlpha(_ sender: NSMenuItem) {
        guard let a = sender.representedObject as? CGFloat else { return }
        YabomishPrefs.fixedAlpha = a
        backdrop?.alphaValue = a
    }

    @objc private func menuSetFontSize(_ sender: NSMenuItem) {
        guard let size = sender.representedObject as? CGFloat else { return }
        // 寫當下模式對應的鍵:cursor 模式讀 fontSize、fixed 讀 fixedFontSize——
        // 原先無條件寫 fixedFontSize,cursor 模式調完整整沒反應(使用者回報鏈)
        if isFixedMode {
            YabomishPrefs.fixedFontSize = size
        } else {
            YabomishPrefs.fontSize = size
        }
        rebuildCurrentMode()
        if isFixed { repositionFixed() }
    }

    @objc private func menuToggleMode() {
        // 英文 override 在役時寫英文模式:寫全局 panelPosition 會讓可見英文窗無反應,
        // 反而默默翻掉中文窗下次顯示(override 破壞了 isFixed 與 panelPosition 的同一性)
        if fixedOverride != nil {
            YabomishPrefs.englishPanelMode = isFixed ? "cursor" : "fixed"
        } else {
            YabomishPrefs.panelPosition = isFixed ? "cursor" : "fixed"
        }
        hide()
    }
}
