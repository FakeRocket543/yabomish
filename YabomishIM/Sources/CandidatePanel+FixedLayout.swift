import Cocoa

extension CandidatePanel {
    // 固定模式點擊命中範圍：rebuildFixedLabel 逐段量測候選字寬度，
    // 記下每個候選字在整行文字中的 x 區間；mouseDown 依此精確點選，
    // 不再誤送第一個候選字
    struct FixedHitRange {
        let candIdx: Int
        let start: CGFloat  // 相對整行文字原點的 x 起點
        let width: CGFloat
    }
    struct FixedHitRect {
        let candIdx: Int
        let rect: NSRect  // contentView 座標（左下原點）
    }

    // MARK: - Fixed mode (horizontal bar above Dock)

    func showFixed() {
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

    func switchToFixedLayout() {
        NSLayoutConstraint.deactivate(stackConstraints)
        NSLayoutConstraint.activate(fixedConstraints)
        stackView.isHidden = true
        fixedLabel.isHidden = false
        applySurface(fixed: true)
    }

    func rebuildFixedLabel() {
        let start = pageStart
        let end = min(start + pageSize, candidates.count)
        let sep = "  "
        let fontSize = YabomishPrefs.fixedFontSize
        // 個性化（與 HUD 共用 toast* 偏好）：system 保留原字體，自訂風格走共享解析
        let fontStyle = YabomishPrefs.toastFontStyle
        let baseFont = fontStyle == "system"
            ? CandidatePanelStyle.cachedFont(size: fontSize)
            : CandidatePanelStyle.cachedStyledFont(style: fontStyle, size: fontSize, weight: .regular)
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
                    : CandidatePanelStyle.cachedStyledFont(style: fontStyle, size: fontSize, weight: .bold))
                : font
            let boldFont = hc
                ? applyingEnglishFont(base: baseBold, size: fontSize, weight: .bold)
                : baseBold
            var normal: [NSAttributedString.Key: Any] = [.font: boldFont,
                                                       .foregroundColor: customColor ?? NSColor.labelColor]
            if hc { normal[.shadow] = CandidatePanelStyle.hcShadow }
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
            let tagFont = CandidatePanelStyle.cachedFont(size: YabomishPrefs.fixedFontSize * 0.65)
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
    func rebuildFixedHitRects() {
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

    func repositionFixed() {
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

    func dockBottomHeight(screen: NSScreen) -> CGFloat {
        let diff = screen.visibleFrame.minY - screen.frame.minY
        return max(diff, 0)
    }
}
