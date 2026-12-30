import Carbon
import Cocoa
import InputMethodKit

/// Serializes async clipboard actions across translation and OCR because both
/// use the single status HUD slot and clipboard fallback. All access is from
/// the IM main thread.
private enum ClipboardActionRequestGate {
    private static var token = 0

    static func next() -> Int {
        token += 1
        return token
    }

    static var current: Int { token }
}

/// 剪貼簿非同步操作（翻譯／OCR）與 IMK controller 之間的最小介面。
/// 協調器只持有弱 host，不直接依賴 controller 的其餘狀態。
protocol ClipboardActionHost: AnyObject {
    var clipboardActionClient: (NSObjectProtocol & IMKTextInput)? { get }
    var clipboardActionSelectedRange: NSRange? { get }
    var clipboardActionComposing: Bool { get }
    var clipboardActionSessionActive: Bool { get }
    func clipboardActionShowProgressToast(_ text: String)
    func clipboardActionShowStatusToast(_ text: String, duration: TimeInterval)
    func clipboardActionDismissStatusToast()
    func clipboardActionPasteText(_ text: String)
    func clipboardActionPlayErrorSound()
}

// MARK: - Translation

/// Carries the main-thread completion context into a detached Task without
/// capturing the host strongly.
private final class TranslationCompletionBox: @unchecked Sendable {
    weak var host: (any ClipboardActionHost)?
    let client: (NSObjectProtocol & IMKTextInput)?
    let selectedRange: NSRange?
    let changeCount: Int
    let sessionGeneration: Int
    let requestToken: Int
    /// Filled once the source text is known (clipboard text or OCR result).
    var sourceLength: Int
    let startedAt: Date
    /// Set on the main thread when the detached task completes; guards against
    /// a late progress update overwriting the final status toast.
    var finalized = false

    init(host: ClipboardActionHost,
         client: (NSObjectProtocol & IMKTextInput)?,
         selectedRange: NSRange?,
         changeCount: Int,
         sessionGeneration: Int,
         requestToken: Int,
         sourceLength: Int,
         startedAt: Date) {
        self.host = host
        self.client = client
        self.selectedRange = selectedRange
        self.changeCount = changeCount
        self.sessionGeneration = sessionGeneration
        self.requestToken = requestToken
        self.sourceLength = sourceLength
        self.startedAt = startedAt
    }
}

/// `,,TR`: on-device Translation.framework flow, extracted from the IMK controller.
final class ClipboardTranslationCoordinator: @unchecked Sendable {
    private static var sessionGeneration = 0
    private let secureInputEnabled: () -> Bool

    init(secureInputEnabled: @escaping () -> Bool = { IsSecureEventInputEnabled() }) {
        self.secureInputEnabled = secureInputEnabled
    }

    /// Bumped when the IM session changes (activate/deactivate). Results may
    /// paste only while the session generation and initiating client still match.
    func sessionChanged() {
        Self.sessionGeneration += 1
    }

    func request(target: String, host: ClipboardActionHost) {
        let requestToken = ClipboardActionRequestGate.next()
        host.clipboardActionDismissStatusToast()
        guard !secureInputEnabled() else {
            showStatus("安全輸入期間不翻譯", host: host)
            return
        }
        guard SystemTranslationService.isAvailable else {
            showError(TranslationError.runtimeUnavailable.toastMessage, host: host)
            return
        }
        guard let normalizedTarget = TranslationSupport.normalizedResolvedTarget(target) else {
            showError("未知翻譯目標：\(target)", host: host)
            return
        }
        let hasImage: Bool
        #if os(macOS)
        hasImage = ClipboardProcessor.hasImage()
        #else
        hasImage = false
        #endif
        switch TranslationSupport.clipboardTranslationInput(
            text: ClipboardProcessor.plainText(), hasImage: hasImage
        ) {
        case .text(let text):
            guard let source = prepareSource(for: text, target: normalizedTarget, host: host) else { return }
            let box = makeCompletionBox(host: host, requestToken: requestToken,
                                        sourceLength: text.count)
            startTranslation(text: text, source: source, target: normalizedTarget, box: box)
        case .image:
            #if os(macOS)
            startImageTranslation(target: normalizedTarget, requestToken: requestToken,
                                  host: host)
            #endif
        case .empty:
            showError(TranslationError.emptyClipboard.toastMessage, host: host)
        }
    }

    private func makeCompletionBox(host: ClipboardActionHost,
                                   requestToken: Int,
                                   sourceLength: Int) -> TranslationCompletionBox {
        TranslationCompletionBox(
            host: host,
            client: host.clipboardActionClient,
            selectedRange: host.clipboardActionSelectedRange,
            changeCount: NSPasteboard.general.changeCount,
            sessionGeneration: Self.sessionGeneration,
            requestToken: requestToken,
            sourceLength: sourceLength,
            startedAt: Date()
        )
    }

    /// Validate text that is about to be translated, showing the same status
    /// errors for clipboard text and OCR-derived text. Returns the detected
    /// source language, or nil after showing a user-facing error.
    private func prepareSource(for text: String,
                               target: String,
                               host: ClipboardActionHost) -> String? {
        guard TranslationSupport.validateTranslatableText(text) else {
            showError(TranslationError.noTranslatableText.toastMessage, host: host)
            return nil
        }
        if let lengthError = TranslationSupport.lengthError(for: text) {
            showError(lengthError.toastMessage, host: host)
            return nil
        }
        let source: String
        switch TranslationSupport.detectSource(text) {
        case .success(let detection):
            source = detection.source
        case .failure(let error):
            showError(error.toastMessage, host: host)
            return nil
        }
        if TranslationSupport.sameLanguage(source, target) {
            showError(TranslationError.sameLanguage(target).toastMessage, host: host)
            return nil
        }
        return source
    }

    private func showStatus(_ text: String, host: ClipboardActionHost) {
        host.clipboardActionShowStatusToast(text, duration: ClipboardDeliveryPolicy.statusToastDuration)
    }

    /// 明確失敗：保留 HUD 文字，另請求可選提示音（設定關閉／安全輸入由播放器擋下）。
    private func showError(_ text: String, host: ClipboardActionHost) {
        showStatus(text, host: host)
        host.clipboardActionPlayErrorSound()
    }

    private func startTranslation(text: String, source: String, target: String,
                                  box: TranslationCompletionBox) {
        guard let host = box.host else { return }
        let sourceLabel = TranslationSupport.displayName(for: source)
        let targetLabel = TranslationSupport.displayName(for: target)
        box.sourceLength = text.count
        host.clipboardActionShowProgressToast(
            "翻譯中… \(sourceLabel) → \(targetLabel)（\(text.count) 字）")

        Task.detached(priority: .userInitiated) { [self] in
            let result = await SystemTranslationService.translate(
                text: text, source: source, target: target,
                onProgress: { done, total in
                    guard total > 1 else { return }
                    DispatchQueue.main.async {
                        guard ClipboardActionRequestGate.current == box.requestToken,
                              !box.finalized,
                              Self.sessionGeneration == box.sessionGeneration,
                              let host = box.host,
                              host.clipboardActionSessionActive else { return }
                        host.clipboardActionShowProgressToast(
                            "翻譯中… \(sourceLabel) → \(targetLabel)（第 \(done)/\(total) 段）")
                    }
                })
            DispatchQueue.main.async { [self] in
                box.finalized = true
                let superseded = ClipboardActionRequestGate.current != box.requestToken
                guard let host = box.host else {
                    // Host released while translating: only write the clipboard
                    // if nobody superseded the request and the user has not
                    // copied something newer.
                    if !superseded, !secureInputEnabled(),
                       case .success(let translated) = result,
                       NSPasteboard.general.changeCount == box.changeCount {
                        Self.putTranslationOnClipboard(translated)
                    }
                    return
                }
                finishTranslation(result, box: box, host: host, source: source, target: target)
            }
        }
    }

    private func finishTranslation(_ result: Result<String, TranslationError>,
                                   box: TranslationCompletionBox,
                                   host: ClipboardActionHost,
                                   source: String,
                                   target: String) {
        // A newer clipboard action owns the result slot; drop this result silently.
        guard ClipboardActionRequestGate.current == box.requestToken else { return }
        // Secure input can begin while translation is in flight; never insert
        // or overwrite anything in that state.
        guard !secureInputEnabled() else {
            showStatus("安全輸入期間不貼上翻譯結果", host: host)
            return
        }
        switch result {
        case .failure(let error):
            showError(error.toastMessage, host: host)
        case .success(let text):
            let sameClient = box.client.map { host.clipboardActionClient === $0 } ?? false
            let focusUnchanged = Self.sessionGeneration == box.sessionGeneration
                && host.clipboardActionSessionActive
                && sameClient
            let clipboardUnchanged = NSPasteboard.general.changeCount == box.changeCount
            let selectionUnchanged = focusUnchanged
                && host.clipboardActionSelectedRange == box.selectedRange
            let decision = ClipboardDeliveryPolicy.decide(
                sourceLength: box.sourceLength,
                elapsed: Date().timeIntervalSince(box.startedAt),
                clipboardUnchanged: clipboardUnchanged,
                focusUnchanged: focusUnchanged,
                composing: host.clipboardActionComposing,
                selectionUnchanged: selectionUnchanged
            )
            switch decision {
            case .autoPaste:
                showStatus(
                    "已翻譯：\(TranslationSupport.displayName(for: source)) → \(TranslationSupport.displayName(for: target))",
                    host: host)
                host.clipboardActionPasteText(text)
            case .clipboardOnly(let reason):
                switch reason {
                case .clipboardChanged:
                    showStatus("翻譯完成，但剪貼簿已變更，未貼上", host: host)
                case .focusChanged, .composing, .selectionChanged, .longText, .slow:
                    Self.putTranslationOnClipboard(text)
                    let count = text.count
                    let message: String
                    switch reason {
                    case .focusChanged:
                        message = "焦點已切換：翻譯結果已放入剪貼簿（\(count) 字），按 Cmd+V 貼上（或 ,,V）"
                    case .composing:
                        message = "組字中：翻譯結果已放入剪貼簿（\(count) 字），按 Cmd+V 貼上（或 ,,V）"
                    case .selectionChanged:
                        message = "游標已變更：翻譯結果已放入剪貼簿（\(count) 字），按 Cmd+V 貼上（或 ,,V）"
                    case .longText, .slow:
                        message = "翻譯完成（\(count) 字）：已放入剪貼簿，按 Cmd+V 貼上（或 ,,V）"
                    case .clipboardChanged:
                        message = ""
                    }
                    showStatus(message, host: host)
                }
            }
        }
    }

    private static func putTranslationOnClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    #if os(macOS)
    /// `,,TR` on an image-only clipboard: run Vision OCR first, then feed the
    /// recognized text through the normal translation validation/progress and
    /// delivery flow. A text clipboard keeps priority when both are present.
    private func startImageTranslation(target: String, requestToken: Int, host: ClipboardActionHost) {
        let box = makeCompletionBox(host: host, requestToken: requestToken, sourceLength: 0)
        guard let image = ClipboardProcessor.clipboardImage() else {
            showError("剪貼簿沒有可辨識的圖片", host: host)
            return
        }
        host.clipboardActionShowProgressToast("圖片文字辨識中…（完成後翻譯）")

        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let outcome: TranslationImageOCRResult
            switch ClipboardOCR.recognizeText(in: image) {
            case .success(let text): outcome = .success(text)
            case .failure(let error): outcome = .failure(error.localizedDescription)
            }
            DispatchQueue.main.async { [self] in
                guard ClipboardActionRequestGate.current == box.requestToken else { return }
                guard let host = box.host else { return }
                guard !secureInputEnabled() else {
                    showStatus("安全輸入期間不翻譯", host: host)
                    return
                }
                switch outcome {
                case .failure(let message):
                    showError("OCR 失敗：\(message)", host: host)
                case .success(let raw):
                    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else {
                        showError("圖片中沒有辨識到文字", host: host)
                        return
                    }
                    guard NSPasteboard.general.changeCount == box.changeCount else {
                        showStatus("剪貼簿已變更，未翻譯圖片文字", host: host)
                        return
                    }
                    guard let source = prepareSource(for: trimmed, target: target, host: host) else {
                        return
                    }
                    startTranslation(text: trimmed, source: source, target: target, box: box)
                }
            }
        }
    }
    #endif
}

#if os(macOS)
private enum TranslationImageOCRResult: Sendable {
    case success(String)
    case failure(String)
}
#endif

// MARK: - Vision OCR

#if os(macOS)
private enum ClipboardOCROutcome: Sendable {
    case success(String)
    case failure(String)
}

/// Main-thread completion context for a background Vision request.
private final class OCRCompletionBox: @unchecked Sendable {
    weak var host: (any ClipboardActionHost)?
    let client: (NSObjectProtocol & IMKTextInput)?
    let selectedRange: NSRange?
    let changeCount: Int
    let sessionGeneration: Int
    let requestToken: Int
    let startedAt: Date

    init(host: ClipboardActionHost,
         client: (NSObjectProtocol & IMKTextInput)?,
         selectedRange: NSRange?,
         changeCount: Int,
         sessionGeneration: Int,
         requestToken: Int,
         startedAt: Date) {
        self.host = host
        self.client = client
        self.selectedRange = selectedRange
        self.changeCount = changeCount
        self.sessionGeneration = sessionGeneration
        self.requestToken = requestToken
        self.startedAt = startedAt
    }
}
#endif

/// `,,VA` image fallback: Vision OCR flow, extracted from the IMK controller.
final class ClipboardOCRCoordinator: @unchecked Sendable {
    private static var sessionGeneration = 0

    func sessionChanged() {
        Self.sessionGeneration += 1
    }

    func request(host: ClipboardActionHost) {
        let requestToken = ClipboardActionRequestGate.next()
        host.clipboardActionDismissStatusToast()
        #if os(macOS)
        guard !IsSecureEventInputEnabled() else {
            showStatus("安全輸入期間不辨識圖片", host: host)
            return
        }
        let changeCount = NSPasteboard.general.changeCount
        guard let image = ClipboardProcessor.clipboardImage() else {
            showError("剪貼簿沒有可辨識的圖片", host: host)
            return
        }
        let box = OCRCompletionBox(
            host: host,
            client: host.clipboardActionClient,
            selectedRange: host.clipboardActionSelectedRange,
            changeCount: changeCount,
            sessionGeneration: Self.sessionGeneration,
            requestToken: requestToken,
            startedAt: Date()
        )
        host.clipboardActionShowProgressToast("圖片文字辨識中…")

        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let outcome: ClipboardOCROutcome
            switch ClipboardOCR.recognizeText(in: image) {
            case .success(let text): outcome = .success(text)
            case .failure(let error): outcome = .failure(error.localizedDescription)
            }
            DispatchQueue.main.async { [self] in
                let superseded = ClipboardActionRequestGate.current != box.requestToken
                guard let host = box.host else {
                    if !superseded, !IsSecureEventInputEnabled(),
                       case .success(let raw) = outcome {
                        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty,
                           NSPasteboard.general.changeCount == box.changeCount {
                            Self.putOCRTextOnClipboard(
                                ClipboardProcessor.autoConvert(trimmed).text)
                        }
                    }
                    return
                }
                finishOCR(outcome, box: box, host: host)
            }
        }
        #else
        host.clipboardActionShowStatusToast("圖片文字辨識僅支援 macOS",
                                           duration: ClipboardDeliveryPolicy.statusToastDuration)
        #endif
    }

    private func showStatus(_ text: String, host: ClipboardActionHost) {
        host.clipboardActionShowStatusToast(text, duration: ClipboardDeliveryPolicy.statusToastDuration)
    }

    private func showError(_ text: String, host: ClipboardActionHost) {
        showStatus(text, host: host)
        host.clipboardActionPlayErrorSound()
    }

    #if os(macOS)
    private func finishOCR(_ outcome: ClipboardOCROutcome,
                           box: OCRCompletionBox,
                           host: ClipboardActionHost) {
        guard ClipboardActionRequestGate.current == box.requestToken else { return }
        guard !IsSecureEventInputEnabled() else {
            showStatus("安全輸入期間不貼上 OCR 結果", host: host)
            return
        }
        switch outcome {
        case .failure(let message):
            showError("OCR 失敗：\(message)", host: host)
        case .success(let raw):
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                showError("圖片中沒有辨識到文字", host: host)
                return
            }
            let auto = ClipboardProcessor.autoConvert(trimmed)
            let sameClient = box.client.map { host.clipboardActionClient === $0 } ?? false
            let focusUnchanged = Self.sessionGeneration == box.sessionGeneration
                && host.clipboardActionSessionActive
                && sameClient
            let clipboardUnchanged = NSPasteboard.general.changeCount == box.changeCount
            let selectionUnchanged = focusUnchanged
                && host.clipboardActionSelectedRange == box.selectedRange
            let decision = ClipboardDeliveryPolicy.decide(
                sourceLength: auto.text.count,
                elapsed: Date().timeIntervalSince(box.startedAt),
                clipboardUnchanged: clipboardUnchanged,
                focusUnchanged: focusUnchanged,
                composing: host.clipboardActionComposing,
                selectionUnchanged: selectionUnchanged
            )
            switch decision {
            case .autoPaste:
                showStatus("OCR：\(auto.action.toast)", host: host)
                host.clipboardActionPasteText(auto.text)
            case .clipboardOnly(let reason):
                switch reason {
                case .clipboardChanged:
                    showStatus("OCR 完成，但剪貼簿已變更，未貼上", host: host)
                case .focusChanged, .composing, .selectionChanged, .longText, .slow:
                    Self.putOCRTextOnClipboard(auto.text)
                    let count = auto.text.count
                    let message: String
                    switch reason {
                    case .focusChanged:
                        message = "焦點已切換：OCR 結果已放入剪貼簿（\(count) 字），按 Cmd+V 貼上（或 ,,V）"
                    case .composing:
                        message = "組字中：OCR 結果已放入剪貼簿（\(count) 字），按 Cmd+V 貼上（或 ,,V）"
                    case .selectionChanged:
                        message = "游標已變更：OCR 結果已放入剪貼簿（\(count) 字），按 Cmd+V 貼上（或 ,,V）"
                    case .longText, .slow:
                        message = "OCR 完成（\(count) 字）：已放入剪貼簿，按 Cmd+V 貼上（或 ,,V）"
                    case .clipboardChanged:
                        message = ""
                    }
                    showStatus(message, host: host)
                }
            }
        }
    }

    private static func putOCRTextOnClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    #endif
}

// MARK: - Controller wiring

extension YabomishInputController: ClipboardActionHost {
    var clipboardActionClient: (NSObjectProtocol & IMKTextInput)? { engineClient }
    var clipboardActionSelectedRange: NSRange? { engineClient?.selectedRange() }
    var clipboardActionComposing: Bool { !engine.composing.isEmpty }
    var clipboardActionSessionActive: Bool { Self.activeSession === self }
    func clipboardActionShowProgressToast(_ text: String) {
        HUDToastPresenter.shared.showStatusToast(text, duration: nil)
    }
    func clipboardActionShowStatusToast(_ text: String, duration: TimeInterval) {
        HUDToastPresenter.shared.showStatusToast(text, duration: duration)
    }
    func clipboardActionDismissStatusToast() {
        HUDToastPresenter.shared.dismissStatusToast()
    }
    func clipboardActionPasteText(_ text: String) { engineDidPasteText(text) }
    func clipboardActionPlayErrorSound() { SoundEffectPlayer.shared.playError() }

    func engineDidRequestTranslation(target: String) {
        translationCoordinator.request(target: target, host: self)
    }

    func engineDidRequestClipboardOCR() {
        ocrCoordinator.request(host: self)
    }
}
