import Cocoa
import QuartzCore

extension CandidatePanel {
    // MARK: - Thumb hint

    /// 是否顯示拇指提示（pref 開＋有手別＋組字中＋模式閘門通過）。
    /// 模式閘門：spaceThumbHintMode == "cursor"（預設）時僅隨游標模式顯示，
    /// "always" 則 fixed/fallbackFixed 也顯示。
    var thumbHintActive: Bool {
        guard YabomishPrefs.spaceThumbHint,
              thumbHintSide != nil,
              !composingText.isEmpty else { return false }
        if isFixedMode { return YabomishPrefs.spaceThumbHintMode == "always" }
        return true
    }

    /// 色點要占的底部保留條帶高度：點徑＋上下各 4pt。啟用時把候選列往上推，
    /// 點落在條帶內不再壓到最後一列候選字（直排模式左下點曾蓋到「0」標籤）。
    var thumbHintGutter: CGFloat {
        thumbHintActive ? YabomishPrefs.spaceThumbHintSize + 8 : 0
    }

    /// 拇指色點：只顯示「這次該按的那側」——左手碼→右下（右手拇指色）、
    /// 右手碼→左下（左手拇指色）。對側不顯示：一亮一暗對比太小等於沒提示。
    /// pref 關／無手別／非組字／模式閘門不通過時移除並收回保留條帶。
    func updateThumbHintDots() {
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
    func applyThumbHintLayout() {
        let g = thumbHintGutter
        var insets = stackView.edgeInsets
        insets.bottom = 4 + g
        stackView.edgeInsets = insets
        fixedCenterYConstraint?.constant = -g / 2
    }

    // MARK: - Surface

    /// 依 (模式, visualEffects) 重建背景層：
    /// none→純色不透明、full+macOS26→玻璃、其餘→原材質。
    /// fixedAlpha 只套在背景層——窗體可幽靈化，文字永遠不透明。
    func applySurface(fixed: Bool) {
        guard let host = contentView else { return }
        backdrop?.removeFromSuperview()
        let bg = CandidatePanelStyle.makeBackdrop(fixed: fixed)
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

    // MARK: - Accessibility

    func setupAccessibility() {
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

    func throttledA11yNotify() {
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

    var useReducedMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}
