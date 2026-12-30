import Cocoa

extension CandidatePanel {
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
