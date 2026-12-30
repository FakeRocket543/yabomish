import Cocoa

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
    var thumbHintDots: [ThumbSide: NSView] = [:]

    // MARK: - Style attribute cache state

    var cachedFixedFont: NSFont?
    var cachedHC: Bool?
    var cachedStyleSig: String?
    var cachedNormalAttrs: [NSAttributedString.Key: Any]?
    var cachedHighlightAttrs: [NSAttributedString.Key: Any]?

    var lastA11yNotify: TimeInterval = 0
    private var prefsChangedToken: (any NSObjectProtocol)?
    var dragCursorPushed = false
    var hoverCursorPushed = false

    // MARK: - Shared state

    var candidates: [String] = []
    var selKeys: [Character] = []
    /// 目前反白的候選索引；nil = 不反白（純聯想顯示且使用者關閉預選）。
    var highlightIndex: Int? = 0
    let pageSize = 9
    private var showGeneration = 0
    var onCandidateSelected: ((String) -> Void)?

    // MARK: - Cursor-mode views

    let stackView = NSStackView()
    var labels: [OutlinedLabel] = []
    var pageIndicator: NSTextField!

    var stackConstraints: [NSLayoutConstraint] = []
    var fixedConstraints: [NSLayoutConstraint] = []
    /// fixedLabel 垂直置中約束；拇指提示條帶啟用時改 constant 上移文字
    var fixedCenterYConstraint: NSLayoutConstraint?

    /// 視覺背景層：材質/玻璃/純色，壓在內容之下；透明度只作用於它，文字不透明。
    var backdrop: NSView?

    // MARK: - Fixed-mode views

    let fixedLabel = OutlinedLabel(labelWithString: "")
    var dragOffset: NSPoint = .zero
    /// mouseDown 時的窗框 Y——mouseUp 比對用,分辨真拖曳與純點擊。
    var dragStartY: CGFloat = 0
    var composingText = ""
    var targetScreen: NSScreen?
    var modeTag: String = ""  // 當前模式標籤（非 "繁中" 時顯示）

    // 固定模式點擊命中範圍：rebuildFixedLabel 逐段量測候選字寬度，
    // 記下每個候選字在整行文字中的 x 區間；mouseDown 依此精確點選，
    // 不再誤送第一個候選字
    var fixedTextLayout: (textWidth: CGFloat, ranges: [FixedHitRange])?
    var fixedHitRects: [FixedHitRect] = []

    /// 英文模式可逐次覆寫定位(show() 參數帶入);nil=讀全局,中文行為零變動
    var fixedOverride: Bool? = nil
    var isFixed: Bool { fixedOverride ?? (YabomishPrefs.panelPosition == "fixed") }
    var effectiveScreen: NSScreen { targetScreen ?? NSScreen.main ?? NSScreen.screens[0] }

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
            label.font = CandidatePanelStyle.cachedMonoFont(size: YabomishPrefs.fontSize)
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
        pageIndicator.font = CandidatePanelStyle.cachedFont(size: 11)
        pageIndicator.isBordered = false
        pageIndicator.isEditable = false
        pageIndicator.isHidden = true
        stackView.addArrangedSubview(pageIndicator)

        // --- Fixed-mode setup ---
        fixedLabel.font = CandidatePanelStyle.cachedFont(size: YabomishPrefs.fixedFontSize)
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
            self.fixedLabel.font = CandidatePanelStyle.cachedFont(size: 14)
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

    var pageStart: Int { ((highlightIndex ?? 0) / pageSize) * pageSize }

    func keyLabel(_ c: Character) -> String {
        String(c)
    }

    func rebuildCurrentMode() {
        if isFixed || fallbackFixed { rebuildFixedLabel() } else { rebuildLabels() }
    }

    /// 英文候選內容旗標——控制器送英文聯想/英文 AFM 時立起，中文路徑落下。
    var englishContentActive = false

    /// 由控制器依內容語言呼叫；狀態翻轉時即時重建（字體/色/透明度立即生效）。
    func setEnglishContent(_ on: Bool) {
        guard englishContentActive != on else { return }
        englishContentActive = on
        rebuildLabels()
        rebuildFixedLabel()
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
}
