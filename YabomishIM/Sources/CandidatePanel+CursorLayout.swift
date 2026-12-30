import Cocoa

extension CandidatePanel {
    // MARK: - Cursor mode (vertical or horizontal layout)

    var cursorIsHorizontal: Bool { YabomishPrefs.cursorHorizontal }

    func showCursor(at origin: NSPoint) {
        switchToCursorLayout()
        rebuildLabels()
        positionWindow(at: origin)
        orderFront(nil)
    }

    func switchToCursorLayout() {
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

    func rebuildLabels() {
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
                ? (hc ? NSFont.boldSystemFont(ofSize: fontSize) : CandidatePanelStyle.cachedMonoFont(size: fontSize))
                : CandidatePanelStyle.cachedStyledFont(style: fontStyle, size: fontSize, weight: hc ? .bold : .regular)
            label.font = applyingEnglishFont(base: baseFont, size: fontSize, weight: hc ? .bold : .regular)
            label.shadow = hc ? CandidatePanelStyle.hcShadow : nil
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

    func positionWindow(at origin: NSPoint) {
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
}
