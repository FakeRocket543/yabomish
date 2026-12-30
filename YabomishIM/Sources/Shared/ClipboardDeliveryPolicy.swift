import Foundation

/// Shared delivery rules for asynchronous clipboard actions (`,,TR` / `,,VA`).
///
/// The caller already owns the async task and result; this policy only decides
/// whether the result may be auto-pasted at the current cursor, or must be
/// handed over via the pasteboard instead. Long or slow results are never
/// auto-pasted because the caret/document may have changed while waiting.
enum ClipboardDeliveryPolicy {
    static let autoPasteMaxCharacters = 200
    static let autoPasteMaxLatency: TimeInterval = 1.0
    static let statusToastDuration: TimeInterval = 3.0

    enum Reason: Equatable, Sendable {
        case clipboardChanged
        case focusChanged
        case composing
        case selectionChanged
        case longText
        case slow
    }

    enum Decision: Equatable, Sendable {
        case autoPaste
        case clipboardOnly(Reason)
    }

    /// Inputs are snapshots taken at request start/completion. `clipboardUnchanged`
    /// is checked first: if the user copied something newer, nothing (not even a
    /// pasteboard fallback) may overwrite it.
    static func decide(sourceLength: Int,
                       elapsed: TimeInterval,
                       clipboardUnchanged: Bool,
                       focusUnchanged: Bool,
                       composing: Bool,
                       selectionUnchanged: Bool) -> Decision {
        if !clipboardUnchanged { return .clipboardOnly(.clipboardChanged) }
        if !focusUnchanged { return .clipboardOnly(.focusChanged) }
        if composing { return .clipboardOnly(.composing) }
        if !selectionUnchanged { return .clipboardOnly(.selectionChanged) }
        if sourceLength > autoPasteMaxCharacters { return .clipboardOnly(.longText) }
        if elapsed > autoPasteMaxLatency { return .clipboardOnly(.slow) }
        return .autoPaste
    }
}
