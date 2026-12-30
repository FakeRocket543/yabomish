#if !MINIMAL
import Cocoa
import InputMethodKit

/// `,,FIX` 的 controller 端：接住 AFM 校對結果、以候選窗預覽，digit 1／滑鼠點擊才替換原文。
extension YabomishInputController: AFMProofreadHost {
    func proofreadContext() -> String { engine.afmContextText }

    func engineDidRequestProofread() {
        afmProofread.request(host: self)
    }

    func proofreadDidStart() {
        afmCompletion.cancelPending()
        dismissAFMGhost()
        cancelSuggestDismiss()
        showModeToast("AFM 校對中⋯")
    }

    func proofreadDidSuggest(_ preview: AFMProofreadPreview) {
        guard isActiveSession, let client = engineClient ?? client() else { return }
        guard engine.composing.isEmpty else {
            showModeToast("校對已取消：組字中")
            return
        }
        dismissAFMGhost()
        engine.clearCandidates()
        cancelSuggestDismiss()
        proofreadPreview = preview
        showProofreadPanel(client: client, preview: preview)
        showCodeHintToast("校對：\(preview.diffSummary)（1 套用，Esc 取消）", duration: 2.0)
    }

    func proofreadDidFail(_ message: String) {
        showModeToast(message)
    }

    /// 校對預覽顯示時，先於一般輸入處理按鍵；回傳 nil 表示取消預覽後由原流程處理此鍵。
    func handleProofreadKey(_ event: NSEvent, client _: NSObjectProtocol & IMKTextInput) -> Bool? {
        guard proofreadPreview != nil else { return nil }
        let keyCode = event.keyCode
        if keyCode == 53 { // Escape
            cancelProofread()
            return true
        }
        if (123...126).contains(keyCode) {
            navigateCandidates(keyCode)
            return true
        }
        if keyCode == 48 || keyCode == 121 { panel.pageDown(); return true }
        if keyCode == 116 { panel.pageUp(); return true }
        if let digit = keyCodeToDigit[keyCode], let selected = panel.selectByKey(digit) {
            if selectProofreadCandidate(selected) { return true }
        }
        // 其他按鍵：取消預覽，讓按鍵照正常流程送入（不吞字）。
        cancelProofread()
        return nil
    }

    /// 滑鼠點選與數字鍵共用的套用／取消入口。
    @discardableResult
    func selectProofreadCandidate(_ selected: String) -> Bool {
        guard let preview = proofreadPreview,
              let idx = preview.panelCandidates.firstIndex(of: selected) else { return false }
        if idx == 0 {
            guard let client = engineClient ?? client() else {
                cancelProofread()
                return true
            }
            applyProofread(preview, client: client)
        } else {
            cancelProofread()
        }
        return true
    }

    func cancelProofread(clearPanel: Bool = true) {
        guard proofreadPreview != nil else { return }
        proofreadPreview = nil
        panel.modeTag = ""
        if clearPanel { panel.hide() }
    }

    private func showProofreadPanel(client: NSObjectProtocol & IMKTextInput, preview: AFMProofreadPreview) {
        let cursorRect = Self.queryCursorRect(client: client, markedLength: 0)
        let hasCursor: Bool = {
            guard cursorRect.minX > 0 || cursorRect.minY > 0 || cursorRect.size.height > 0 else { return false }
            let pt = NSPoint(x: cursorRect.midX, y: cursorRect.midY)
            return NSScreen.screens.contains(where: { $0.visibleFrame.contains(pt) })
        }()
        if hasCursor {
            let pt = NSPoint(x: cursorRect.midX, y: cursorRect.midY)
            panel.targetScreen = NSScreen.screens.first(where: { $0.frame.contains(pt) })
        }
        let useFixed = YabomishPrefs.panelPosition == "fixed"
        let origin: NSPoint
        if useFixed {
            panel.fallbackFixed = false
            origin = .zero
        } else if hasCursor {
            panel.fallbackFixed = false
            origin = NSPoint(x: cursorRect.minX, y: cursorRect.minY)
        } else {
            panel.fallbackFixed = true
            origin = .zero
        }
        panel.avoidanceCaretRect = hasCursor ? cursorRect : nil
        panel.modeTag = "校對"
        panel.setEnglishContent(false)
        panel.thumbHintSide = nil
        panel.show(candidates: preview.panelCandidates, selKeys: ["1", "2"],
                   at: origin, composing: "", preselectFirst: false,
                   fixedOverride: useFixed ? true : nil)
    }

    private func applyProofread(_ preview: AFMProofreadPreview, client: NSObjectProtocol & IMKTextInput) {
        defer {
            proofreadPreview = nil
            panel.modeTag = ""
            panel.hide()
        }
        let original = preview.original
        let length = original.utf16.count
        let sel = client.selectedRange()
        guard sel.location != NSNotFound, sel.length == 0, sel.location >= length else {
            showModeToast("校對失敗：游標位置已變更")
            return
        }
        let range = NSRange(location: sel.location - length, length: length)
        guard client.attributedSubstring(from: range)?.string == original else {
            showModeToast("校對失敗：原文已變更")
            return
        }
        client.insertText(preview.corrected, replacementRange: range)
        engine.replaceAFMContextForProofread(original: original, corrected: preview.corrected)
        noteOutputUnit(preview.corrected)
        showCodeHintToast("已套用校對：\(preview.diffSummary)", duration: 1.5)
    }
}
#endif
