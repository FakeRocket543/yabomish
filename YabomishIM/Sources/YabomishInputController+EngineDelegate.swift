import Cocoa
import InputMethodKit

// InputEngineDelegate／候選窗事件處理的 controller adapter：
// 實際流程在 InputEngineEventHandler，此處僅保留薄轉送與宿主轉接。
extension YabomishInputController: InputEngineDelegate {
    func engineDidUpdateComposing(_ text: String) {
        engineEventHandler.engineDidUpdateComposing(text, host: self)
    }

    func engineDidUpdateCandidates(_ candidates: [String]) {
        engineEventHandler.engineDidUpdateCandidates(candidates, host: self)
    }

    func engineDidCommit(_ text: String) {
        engineEventHandler.engineDidCommit(text, host: self)
    }

    func engineDidCommitPair(_ left: String, _ right: String) {
        engineEventHandler.engineDidCommitPair(left, right, host: self)
    }

    func engineDidClearComposing() {
        engineEventHandler.engineDidClearComposing(host: self)
    }

    func engineDidRepositionPanel() {
        engineEventHandler.engineDidRepositionPanel(host: self)
    }

    func engineDidShowModeHint(_ text: String) {
        engineEventHandler.engineDidShowModeHint(text, host: self)
    }

    func engineDidShowToast(_ text: String) {
        engineEventHandler.engineDidShowToast(text, host: self)
    }

    func engineDidShowErrorToast(_ text: String) {
        engineEventHandler.engineDidShowErrorToast(text, host: self)
    }

    func engineDidShowCodeHint(_ text: String, duration: Double) {
        engineEventHandler.engineDidShowCodeHint(text, duration: duration, host: self)
    }

    func engineDidDeleteBack() {
        engineEventHandler.engineDidDeleteBack(host: self)
    }

    /// 直接透過 IMK client 插入文字（PostEvent 未授權時的 fallback）。
    @discardableResult
    func insertViaClient(_ text: String) -> Bool {
        engineEventHandler.insertViaClient(text, host: self)
    }

    func engineDidPasteText(_ text: String) {
        engineEventHandler.engineDidPasteText(text, host: self)
    }

    func engineDidSuggest(_ suggestions: [String]) {
        engineEventHandler.engineDidSuggest(suggestions, host: self)
    }
}

extension YabomishInputController: InputEngineEventHandlerHost {
    var lastKeyHand: CandidatePanel.ThumbSide? { keyRouter.lastKeyHand }
}

extension YabomishInputController {
    /// 相容入口：游標定位實作已移至 InputCursorLocator。
    static func queryCursorRect(client: IMKTextInput, markedLength: Int) -> NSRect {
        InputCursorLocator.queryCursorRect(client: client, markedLength: markedLength)
    }

    /// 一般聯想（含英文 next-word）面板顯示後的自動收起排程。
    func suggestionPanelDidShow(composing: Bool) {
        engineEventHandler.suggestionPanelDidShow(composing: composing, host: self)
    }

    func cancelSuggestDismiss() {
        engineEventHandler.cancelSuggestDismiss()
    }

    /// 英文候選窗定位解析（englishPanelMode → 是否固定）。
    func resolveEnglishPanelFixed() -> Bool? {
        engineEventHandler.resolveEnglishPanelFixed()
    }
}
