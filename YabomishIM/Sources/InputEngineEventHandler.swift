import Cocoa
import InputMethodKit

/// IMK controller surface needed by InputEngineEventHandler.
protocol InputEngineEventHandlerHost: AnyObject {
    var engine: InputEngine { get }
    var panel: CandidatePanel { get }
    var engineClient: (NSObjectProtocol & IMKTextInput)? { get }
    var engPrefix: String { get }
    var afmCompletion: AFMCompletionCoordinator { get }
    var isActiveSession: Bool { get }
    var isDeactivating: Bool { get }
    var lastKeyHand: CandidatePanel.ThumbSide? { get }
    func showModeHint(_ text: String)
    func showModeToast(_ text: String)
    func showCodeHintToast(_ text: String, duration: Double)
    func resetEnglishSuggestState()
    func afmRearmIfNeeded()
}

/// InputEngineDelegate 的 controller 端流程：marked 組字、候選窗、送出／送出對、
/// 清除、定位、toast／查碼提示、退格、client 直插、貼上、聯想與面板自動收起。
final class InputEngineEventHandler {
    /// 文件空間(轉換後)最後送出單元——delete-back 計量用。
    /// 學習鏈留原字空間(freq 表以原字為鍵),此處必須與文件內容一致,
    /// 否則擴展區字元(俓→𠇹,UTF-16 長 1→2)退格只刪半個字。
    private var _lastOutputUnit = ""

    /// 一般聯想／英文 next-word 面板的自動收起計時（AFM ghost 由 AFM coordinator 自己計時）。
    private var suggestDismissWork: DispatchWorkItem?

    /// CGRequestPostEventAccess 每個 process 只請求一次，避免每次 ,,V 都彈權限視窗。
    private static var didRequestPostEventAccess = false

    func engineDidUpdateComposing(_ text: String, host: InputEngineEventHandlerHost) {
        guard let client = host.engineClient else { return }
        // 組字字碼大小寫只套用在顯示（engine.composing 維持原樣查表）；英文組字不經此路徑。
        let display = ComposingCodeDisplay.display(text, pref: YabomishPrefs.composingCodeCase)
        let attrs: [NSAttributedString.Key: Any] = [
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .foregroundColor: NSColor.textColor
        ]
        let marked = NSAttributedString(string: display, attributes: attrs)
        // IMK offset 以 UTF-16 code unit 計算，非 text.count（Character 數）
        client.setMarkedText(marked, selectionRange: NSRange(location: display.utf16.count, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
    }

    func engineDidUpdateCandidates(_ candidates: [String], host: InputEngineEventHandlerHost) {
        guard let client = host.engineClient else { return }
        if candidates.isEmpty {
            cancelSuggestDismiss()
            host.panel.hide()
        } else {
            showNewEngineCandidatePanel(client: client, host: host)
        }
    }

    func engineDidCommit(_ text: String, host: InputEngineEventHandlerHost) {
        // 任何 commit(含滑鼠點選 AFM ghost)即消費/取代 ghost——清旗標,
        // 避免殘留 true 讓下次按鍵多跑一次無謂的 dismissAFMGhost。
        host.afmCompletion.ghostVisible = false
        guard let client = host.engineClient else { return }
        let range = client.markedRange()
        let output = text.replacingOccurrences(of: "\\n", with: "\n")
        if !output.isEmpty { _lastOutputUnit = String(output.suffix(1)) }
        if output.utf16.count > range.length && range.length > 0 {
            client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                 replacementRange: range)
            client.insertText(output, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        } else {
            client.insertText(output, replacementRange: range)
        }
    }

    func engineDidCommitPair(_ left: String, _ right: String, host: InputEngineEventHandlerHost) {
        guard let client = host.engineClient else { return }
        let range = client.markedRange()
        client.insertText(left + right, replacementRange: range)
        // 游標經 setMarkedText 回退到 right 之前——退格刪的是 left 末字,計量記 left
        if !left.isEmpty { _lastOutputUnit = String(left.suffix(1)) }
        let sel = client.selectedRange()
        if sel.location != NSNotFound && sel.location > 0 {
            // sel.location 為 UTF-16 offset，回退量須以 UTF-16 計算
            client.setMarkedText("", selectionRange: NSRange(location: sel.location - right.utf16.count, length: 0),
                                 replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        }
    }

    func engineDidClearComposing(host: InputEngineEventHandlerHost) {
        guard let client = host.engineClient else { return }
        client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        cancelSuggestDismiss()
        host.panel.hide()
    }

    /// `,,RP`：固定窗歸位中央——對齊/偏移重置為預設並立即重排。
    /// 重排走偏好寫回後的 repositionFixedNow;游標模式下重置照樣生效但無立即視覺。
    func engineDidRepositionPanel(host: InputEngineEventHandlerHost) {
        YabomishPrefs.fixedAlignment = "center"
        YabomishPrefs.fixedYOffset = 8.0
        host.panel.repositionFixedNow()
    }

    func engineDidShowModeHint(_ text: String, host: InputEngineEventHandlerHost) {
        // 模式切換／特殊模式進出：受「模式提示」總開關控制（與切入提示、Caps 大小寫共用）。
        host.showModeHint(text)
    }

    func engineDidShowToast(_ text: String, host: InputEngineEventHandlerHost) {
        // 收編期間（deactivateServer）退出模式流程會觸發 toast，此時焦點已
        // 不在原 client，靜音避免彈到別的 app 畫面上。指令回饋不受模式提示開關影響。
        guard !host.isDeactivating else { return }
        host.showModeToast(text)
    }

    func engineDidShowErrorToast(_ text: String, host: InputEngineEventHandlerHost) {
        engineDidShowToast(text, host: host)
        guard !host.isDeactivating else { return }
        SoundEffectPlayer.shared.playError()
    }

    func engineDidShowCodeHint(_ text: String, duration: Double, host: InputEngineEventHandlerHost) {
        host.showCodeHintToast(text, duration: duration)
    }

    func engineDidDeleteBack(host: InputEngineEventHandlerHost) {
        host.afmRearmIfNeeded()
        guard let client = host.engineClient else { return }
        let sel = client.selectedRange()
        // 刪除單位以最後送出字的 UTF-16 長度計算，避免刪除代理對（emoji 等）的一半
        let unit = max(1, _lastOutputUnit.utf16.count)
        if sel.location != NSNotFound && sel.location >= unit {
            client.insertText("", replacementRange: NSRange(location: sel.location - unit, length: unit))
        }
    }

    /// 直接透過 IMK client 插入文字（PostEvent 未授權時的 fallback）。
    /// 與 engineDidCommit 相同的 marked range 處理；`\n` 還原成真換行。
    /// 回傳 false 表示目前沒有 active client。
    @discardableResult
    func insertViaClient(_ text: String, host: InputEngineEventHandlerHost) -> Bool {
        guard let client = host.engineClient else { return false }
        let output = text.replacingOccurrences(of: "\\n", with: "\n")
        let range = client.markedRange()
        if output.utf16.count > range.length && range.length > 0 {
            client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                 replacementRange: range)
            client.insertText(output, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        } else {
            client.insertText(output, replacementRange: range)
        }
        if !output.isEmpty { _lastOutputUnit = String(output.suffix(1)) }
        return true
    }

    func engineDidPasteText(_ text: String, host: InputEngineEventHandlerHost) {
        // 合成 Cmd+V 需要 PostEvent（輔助使用）權限。TCC 未授權——或授權綁在舊版
        // ad-hoc cdhash 上、重裝後失效——時 CGEvent.post 會被靜默丟棄，,,V/VT/VS/VA
        // 看起來完全沒反應。沒有權限就改用 IMK client 直接插入，並一次性請求權限。
        if !CGPreflightPostEventAccess() {
            DebugLog.log("paste: PostEvent 未授權，fallback client.insertText")
            guard insertViaClient(text, host: host) else { return }
            if !Self.didRequestPostEventAccess {
                Self.didRequestPostEventAccess = true
                DispatchQueue.main.async { _ = CGRequestPostEventAccess() }
            }
            return
        }
        // Replace clipboard with processed text, then simulate Cmd+V
        // This preserves newlines better than insertText through IMK
        let pb = NSPasteboard.general
        // 覆蓋剪貼簿前先保存使用者原內容：逐 pasteboard item 記下所有型別的
        // 資料；原剪貼簿為空時 savedItems 為空陣列，稍後還原為空。
        var savedItems: [[NSPasteboard.PasteboardType: Data]] = []
        for item in pb.pasteboardItems ?? [] {
            var data: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                // 跳過 promise 型別：data(forType:) 會同步向來源 app 索取資料，
                // 在打字熱路徑上可能卡頓，且還原後亦無法真正復原該能力
                if type.rawValue.contains("promised-") { continue }
                if let d = item.data(forType: type) { data[type] = d }
            }
            savedItems.append(data)
        }
        pb.clearContents()
        pb.setString(text, forType: .string)
        let ourChangeCount = pb.changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            let src = CGEventSource(stateID: .hidSystemState)
            let vDown = CGEvent(keyboardEventSource: src, virtualKey: 0x09, keyDown: true)
            let vUp = CGEvent(keyboardEventSource: src, virtualKey: 0x09, keyDown: false)
            vDown?.flags = .maskCommand
            vUp?.flags = .maskCommand
            vDown?.post(tap: .cghidEventTap)
            vUp?.post(tap: .cghidEventTap)
        }
        // 貼上通常在數十毫秒內完成，留 0.5 秒緩衝後還原原剪貼簿。僅在
        // changeCount 仍為我們寫入的值時還原（期間使用者未複製其他內容，
        // 也不會和 Maccy 一類剪貼簿管理器的寫入互搶）。靜默還原，不顯示提示。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            guard NSPasteboard.general.changeCount == ourChangeCount else { return }
            NSPasteboard.general.clearContents()
            guard !savedItems.isEmpty else { return }
            let items: [NSPasteboardItem] = savedItems.map { saved in
                let it = NSPasteboardItem()
                for (type, data) in saved { it.setData(data, forType: type) }
                return it
            }
            NSPasteboard.general.writeObjects(items)
        }
    }

    func engineDidSuggest(_ suggestions: [String], host: InputEngineEventHandlerHost) {
        guard let client = host.engineClient else { return }
        DebugLog.log("engineDidSuggest: \(suggestions.count) suggestions")
        if host.engine.composing.isEmpty && !suggestions.isEmpty {
            host.engine.setCandidates(suggestions)
            showNewEngineCandidatePanel(client: client, host: host)
        }
    }

    private func showNewEngineCandidatePanel(client: NSObjectProtocol & IMKTextInput, host: InputEngineEventHandlerHost) {
        let candidates = host.engine.currentCandidates
        guard !candidates.isEmpty else { host.panel.hide(); return }

        let markedLen = client.markedRange().length
        let cursorRect = InputCursorLocator.queryCursorRect(client: client, markedLength: markedLen > 0 ? markedLen : 0)

        let hasCursor: Bool = {
            guard cursorRect.minX > 0 || cursorRect.minY > 0
                  || cursorRect.size.height > 0 else { return false }
            let pt = NSPoint(x: cursorRect.midX, y: cursorRect.midY)
            return NSScreen.screens.contains(where: { $0.visibleFrame.contains(pt) })
        }()
        if hasCursor {
            let pt = NSPoint(x: cursorRect.midX, y: cursorRect.midY)
            host.panel.targetScreen = NSScreen.screens.first(where: { $0.frame.contains(pt) })
        }

        // 英文模式(含 AFM 續寫)吃 englishPanelMode 獨立定位;中文照全局 panelPosition
        let engFixedOverride: Bool? = host.engine.isEnglishMode ? resolveEnglishPanelFixed() : nil
        let useFixedHere: Bool = engFixedOverride ?? (YabomishPrefs.panelPosition == "fixed")
        let origin: NSPoint
        if useFixedHere {
            host.panel.fallbackFixed = false; origin = .zero
        } else if hasCursor {
            host.panel.fallbackFixed = false; origin = NSPoint(x: cursorRect.minX, y: cursorRect.minY)
        } else {
            host.panel.fallbackFixed = true; origin = .zero
        }
        // 固定窗碰撞迴避用：餵入本輪插入點矩形（無效則 nil,迴避不動作）
        host.panel.avoidanceCaretRect = hasCursor ? cursorRect : nil

        host.panel.modeTag = host.engine.currentModeLabel
        // 中英分色：英文模式下的 AFM 續寫也是英文內容，跟英文聯想同樣式。
        host.panel.setEnglishContent(host.engine.isEnglishMode)
        // 拇指提示：左手碼 → .right（右下點）、右手碼 → .left（左下點）；
        // 僅組字中顯示，pref 關時 CandidatePanel 內部自己攔下。
        host.panel.thumbHintSide = host.lastKeyHand
        // 純聯想顯示（組字已空）依偏好決定是否預先反白第一個候選；
        // 組字候選一律反白第一個
        let preselect = !host.engine.composing.isEmpty || YabomishPrefs.suggestPreselect
        host.panel.show(candidates: candidates, selKeys: host.engine.selKeys, at: origin, composing: host.engine.composing,
                        preselectFirst: preselect, fixedOverride: engFixedOverride)
        suggestionPanelDidShow(composing: !host.engine.composing.isEmpty, host: host)
    }

    /// 一般聯想（含英文 next-word）面板顯示後，依「聯想候選窗停留秒數」自動收起。
    /// 0=不清除；組字中／AFM ghost 不排程（AFM 由 AFMCompletionCoordinator 自行計時）。
    func suggestionPanelDidShow(composing: Bool, host: InputEngineEventHandlerHost) {
        cancelSuggestDismiss()
        guard !composing, !host.afmCompletion.ghostVisible, YabomishPrefs.suggestEnabled else { return }
        let timeout = YabomishPrefs.suggestDisplayTimeout
        guard timeout > 0 else { return }
        let work = DispatchWorkItem { [weak self, weak host] in
            guard let self, let host else { return }
            self.suggestDismissWork = nil
            guard host.isActiveSession, host.panel.isVisible_,
                  host.engine.composing.isEmpty, host.engPrefix.isEmpty,
                  !host.afmCompletion.ghostVisible else { return }
            host.engine.clearCandidates()
            host.resetEnglishSuggestState()
            host.panel.hide()
        }
        suggestDismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)
    }

    func cancelSuggestDismiss() {
        suggestDismissWork?.cancel()
        suggestDismissWork = nil
    }

    /// 英文候選窗定位解析:englishPanelMode cursor/fixed/inherit -> 是否固定。
    /// 英文聯想面板與共用候選面板(AFM 續寫等 engine.isEnglishMode 路徑)共用,
    /// 兩者對同一模式必須給同一答案,否則英文窗會在跟隨與固定之間跳。
    /// 呼叫方以 engine.isEnglishMode 決定是否採用(nil 由呼叫方傳給 show,代表走全局 panelPosition)。
    func resolveEnglishPanelFixed() -> Bool? {
        EnglishPanelPosition.fixed(mode: YabomishPrefs.englishPanelMode,
                                   globalFixed: YabomishPrefs.panelPosition == "fixed")
    }
}
