import Carbon
import Cocoa
import InputMethodKit

/// 剪貼簿非同步操作（翻譯／OCR）與 IMK controller 之間的最小介面。
/// 協調器只持有弱 host，不直接依賴 controller 的其餘狀態。
protocol ClipboardActionHost: AnyObject {
    var clipboardActionClient: (NSObjectProtocol & IMKTextInput)? { get }
    var clipboardActionComposing: Bool { get }
    var clipboardActionSessionActive: Bool { get }
    func clipboardActionShowToast(_ text: String)
    func clipboardActionPasteText(_ text: String)
}

// MARK: - Translation

/// Carries the main-thread completion context into a detached Task without
/// capturing the host strongly.
private final class TranslationCompletionBox: @unchecked Sendable {
    weak var host: (any ClipboardActionHost)?
    let client: (NSObjectProtocol & IMKTextInput)?
    let changeCount: Int
    let sessionGeneration: Int
    let requestToken: Int

    init(host: ClipboardActionHost,
         client: (NSObjectProtocol & IMKTextInput)?,
         changeCount: Int,
         sessionGeneration: Int,
         requestToken: Int) {
        self.host = host
        self.client = client
        self.changeCount = changeCount
        self.sessionGeneration = sessionGeneration
        self.requestToken = requestToken
    }
}

/// `,,TR`: on-device Translation.framework flow, extracted from the IMK controller.
final class ClipboardTranslationCoordinator: @unchecked Sendable {
    private static var sessionGeneration = 0
    private static var requestToken = 0

    /// Bumped when the IM session changes (activate/deactivate). Results may
    /// paste only while the session generation and initiating client still match.
    func sessionChanged() {
        Self.sessionGeneration += 1
    }

    func request(target: String, host: ClipboardActionHost) {
        Self.requestToken += 1
        let requestToken = Self.requestToken
        guard !IsSecureEventInputEnabled() else {
            host.clipboardActionShowToast("安全輸入期間不翻譯")
            return
        }
        guard SystemTranslationService.isAvailable else {
            host.clipboardActionShowToast(TranslationError.runtimeUnavailable.toastMessage)
            return
        }
        guard let normalizedTarget = TranslationSupport.normalizedResolvedTarget(target) else {
            host.clipboardActionShowToast("未知翻譯目標：\(target)")
            return
        }
        guard let text = ClipboardProcessor.plainText(),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            host.clipboardActionShowToast(TranslationError.emptyClipboard.toastMessage)
            return
        }
        guard TranslationSupport.validateTranslatableText(text) else {
            host.clipboardActionShowToast(TranslationError.noTranslatableText.toastMessage)
            return
        }
        if let lengthError = TranslationSupport.lengthError(for: text) {
            host.clipboardActionShowToast(lengthError.toastMessage)
            return
        }
        let source: String
        switch TranslationSupport.detectSource(text) {
        case .success(let detection):
            source = detection.source
        case .failure(let error):
            host.clipboardActionShowToast(error.toastMessage)
            return
        }
        if TranslationSupport.sameLanguage(source, normalizedTarget) {
            host.clipboardActionShowToast(TranslationError.sameLanguage(normalizedTarget).toastMessage)
            return
        }
        startTranslation(text: text, source: source, target: normalizedTarget,
                         requestToken: requestToken, host: host)
    }

    private func startTranslation(text: String, source: String, target: String,
                                  requestToken: Int, host: ClipboardActionHost) {
        let box = TranslationCompletionBox(
            host: host,
            client: host.clipboardActionClient,
            changeCount: NSPasteboard.general.changeCount,
            sessionGeneration: Self.sessionGeneration,
            requestToken: requestToken
        )
        host.clipboardActionShowToast(
            "翻譯中… \(TranslationSupport.displayName(for: source)) → \(TranslationSupport.displayName(for: target))")

        Task.detached(priority: .userInitiated) { [self] in
            let result = await SystemTranslationService.translate(text: text, source: source, target: target)
            DispatchQueue.main.async { [self] in
                let superseded = Self.requestToken != box.requestToken
                guard let host = box.host else {
                    // Host released while translating: only write the clipboard
                    // if nobody superseded the request and the user has not
                    // copied something newer.
                    if !superseded, !IsSecureEventInputEnabled(),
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
        // A newer ,,TR request owns the result slot; drop this result silently.
        guard Self.requestToken == box.requestToken else { return }
        // Secure input can begin while translation is in flight; never insert
        // or overwrite anything in that state.
        guard !IsSecureEventInputEnabled() else { return }
        switch result {
        case .failure(let error):
            host.clipboardActionShowToast(error.toastMessage)
        case .success(let text):
            let sameClient = box.client.map { host.clipboardActionClient === $0 } ?? false
            let stale = Self.sessionGeneration != box.sessionGeneration
                || !host.clipboardActionSessionActive
                || !sameClient
            if stale || host.clipboardActionComposing {
                if NSPasteboard.general.changeCount == box.changeCount {
                    Self.putTranslationOnClipboard(text)
                    host.clipboardActionShowToast(stale ? "焦點已切換：翻譯結果已放入剪貼簿"
                                                       : "組字中：翻譯結果已放入剪貼簿")
                } else {
                    host.clipboardActionShowToast("翻譯完成，但剪貼簿已變更，未貼上")
                }
                return
            }
            host.clipboardActionShowToast(
                "已翻譯：\(TranslationSupport.displayName(for: source)) → \(TranslationSupport.displayName(for: target))")
            host.clipboardActionPasteText(text)
        }
    }

    private static func putTranslationOnClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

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
    let changeCount: Int
    let sessionGeneration: Int
    let requestToken: Int

    init(host: ClipboardActionHost,
         client: (NSObjectProtocol & IMKTextInput)?,
         changeCount: Int,
         sessionGeneration: Int,
         requestToken: Int) {
        self.host = host
        self.client = client
        self.changeCount = changeCount
        self.sessionGeneration = sessionGeneration
        self.requestToken = requestToken
    }
}
#endif

/// `,,VA` image fallback: Vision OCR flow, extracted from the IMK controller.
final class ClipboardOCRCoordinator: @unchecked Sendable {
    private static var sessionGeneration = 0
    private static var requestToken = 0

    func sessionChanged() {
        Self.sessionGeneration += 1
    }

    func request(host: ClipboardActionHost) {
        #if os(macOS)
        Self.requestToken += 1
        let requestToken = Self.requestToken
        guard !IsSecureEventInputEnabled() else {
            host.clipboardActionShowToast("安全輸入期間不辨識圖片")
            return
        }
        let changeCount = NSPasteboard.general.changeCount
        guard let image = ClipboardProcessor.clipboardImage() else {
            host.clipboardActionShowToast("剪貼簿沒有可辨識的圖片")
            return
        }
        let box = OCRCompletionBox(
            host: host,
            client: host.clipboardActionClient,
            changeCount: changeCount,
            sessionGeneration: Self.sessionGeneration,
            requestToken: requestToken
        )
        host.clipboardActionShowToast("圖片文字辨識中…")

        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let outcome: ClipboardOCROutcome
            switch ClipboardOCR.recognizeText(in: image) {
            case .success(let text): outcome = .success(text)
            case .failure(let error): outcome = .failure(error.localizedDescription)
            }
            DispatchQueue.main.async { [self] in
                let superseded = Self.requestToken != box.requestToken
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
        host.clipboardActionShowToast("圖片文字辨識僅支援 macOS")
        #endif
    }

    #if os(macOS)
    private func finishOCR(_ outcome: ClipboardOCROutcome,
                           box: OCRCompletionBox,
                           host: ClipboardActionHost) {
        guard Self.requestToken == box.requestToken else { return }
        guard !IsSecureEventInputEnabled() else { return }
        switch outcome {
        case .failure(let message):
            host.clipboardActionShowToast("OCR 失敗：\(message)")
        case .success(let raw):
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                host.clipboardActionShowToast("圖片中沒有辨識到文字")
                return
            }
            let auto = ClipboardProcessor.autoConvert(trimmed)
            let sameClient = box.client.map { host.clipboardActionClient === $0 } ?? false
            let stale = Self.sessionGeneration != box.sessionGeneration
                || !host.clipboardActionSessionActive
                || !sameClient
            let clipboardChanged = NSPasteboard.general.changeCount != box.changeCount
            if stale || clipboardChanged || host.clipboardActionComposing {
                if clipboardChanged {
                    host.clipboardActionShowToast("OCR 完成，但剪貼簿已變更，未貼上")
                } else {
                    Self.putOCRTextOnClipboard(auto.text)
                    host.clipboardActionShowToast(stale ? "焦點已切換：OCR 結果已放入剪貼簿"
                                                        : "組字中：OCR 結果已放入剪貼簿")
                }
                return
            }
            host.clipboardActionShowToast("OCR：\(auto.action.toast)")
            host.clipboardActionPasteText(auto.text)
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
    var clipboardActionComposing: Bool { !engine.composing.isEmpty }
    var clipboardActionSessionActive: Bool { Self.activeSession === self }
    func clipboardActionShowToast(_ text: String) { showModeToast(text) }
    func clipboardActionPasteText(_ text: String) { engineDidPasteText(text) }

    func engineDidRequestTranslation(target: String) {
        translationCoordinator.request(target: target, host: self)
    }

    func engineDidRequestClipboardOCR() {
        ocrCoordinator.request(host: self)
    }
}
