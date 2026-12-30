import Cocoa
import InputMethodKit

// AFM 停頓補全的 controller adapter：狀態與流程在 AFMCompletionCoordinator。
// 此檔僅保留 InputEngineDelegate／deactivate 等呼叫端需要的薄轉送。
extension YabomishInputController: AFMCompletionHost {
    var isActiveSession: Bool { Self.activeSession === self }

    /// 作廢在途 AFM 工作並清本實例狀態（activate／deactivate 兩路徑共用）。
    func invalidateAFMSession(bumpGen: Bool = true) {
        afmCompletion.invalidate(bumpGen: bumpGen)
        #if !MINIMAL
        afmProofread.invalidate(bumpGen: bumpGen)
        proofreadPreview = nil
        #endif
    }

    /// 消滅顯示中的 AFM ghost（任何按鍵活動／commit 時呼叫）。
    func dismissAFMGhost() {
        afmCompletion.dismissGhost(host: self)
    }

    /// 中英模式切換：重新排程 AFM（語言跟隨模式）。
    func handleInputModeChangedForAFM() {
        afmCompletion.handleInputModeChanged(host: self)
    }

    func engineDidAFMSuggest(context: String) {
        afmCompletion.engineDidAFMSuggest(context: context, host: self)
    }

    func engineDidAFMSetStyle(_ text: String) {
        afmCompletion.engineDidAFMSetStyle(text)
    }

    /// 組字退至空時重顯快取建議（不重呼模型）。由 engineDidDeleteBack 呼叫。
    func afmRearmIfNeeded() {
        afmCompletion.afmRearmIfNeeded(host: self)
    }
}
