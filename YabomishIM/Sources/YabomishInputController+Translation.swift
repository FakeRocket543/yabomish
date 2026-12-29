import Carbon
import Cocoa
import InputMethodKit

/// Carries the main-thread completion context into a detached Task without
/// capturing the non-Sendable IMK controller strongly.
private final class TranslationCompletionBox: @unchecked Sendable {
    weak var controller: YabomishInputController?
    let client: (NSObjectProtocol & IMKTextInput)?
    let changeCount: Int
    let sessionGeneration: Int
    let requestToken: Int

    init(controller: YabomishInputController,
         client: (NSObjectProtocol & IMKTextInput)?,
         changeCount: Int,
         sessionGeneration: Int,
         requestToken: Int) {
        self.controller = controller
        self.client = client
        self.changeCount = changeCount
        self.sessionGeneration = sessionGeneration
        self.requestToken = requestToken
    }
}

extension YabomishInputController {
    /// Bumped when the IM session changes. A result may paste only while its
    /// session generation, active session, and initiating client match.
    private static var _translationGeneration = 0
    var translationGeneration: Int {
        get { Self._translationGeneration }
        set { Self._translationGeneration = newValue }
    }

    /// Bumped at the start of every `,,TR` request, including requests that
    /// fail validation. Older in-flight results are superseded and dropped
    /// instead of being written to the clipboard as a false focus-switch.
    private static var _translationRequestToken = 0

    /// `,,TR`: translate clipboard plain text to the configured target language
    /// via the on-device Translation framework (macOS 26+; weak-linked so the
    /// macOS 14 deployment target still launches on older systems).
    func engineDidRequestTranslation(target: String) {
        Self._translationRequestToken += 1
        let requestToken = Self._translationRequestToken
        guard !IsSecureEventInputEnabled() else {
            showModeToast("安全輸入期間不翻譯")
            return
        }
        guard SystemTranslationService.isAvailable else {
            showModeToast(TranslationError.runtimeUnavailable.toastMessage)
            return
        }
        guard let normalizedTarget = TranslationSupport.normalizedResolvedTarget(target) else {
            showModeToast("未知翻譯目標：\(target)")
            return
        }
        guard let text = ClipboardProcessor.plainText(),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showModeToast(TranslationError.emptyClipboard.toastMessage)
            return
        }
        guard TranslationSupport.validateTranslatableText(text) else {
            showModeToast(TranslationError.noTranslatableText.toastMessage)
            return
        }
        if let lengthError = TranslationSupport.lengthError(for: text) {
            showModeToast(lengthError.toastMessage)
            return
        }
        let source: String
        switch TranslationSupport.detectSource(text) {
        case .success(let detection):
            source = detection.source
        case .failure(let error):
            showModeToast(error.toastMessage)
            return
        }
        if TranslationSupport.sameLanguage(source, normalizedTarget) {
            showModeToast(TranslationError.sameLanguage(normalizedTarget).toastMessage)
            return
        }
        startTranslation(text: text, source: source, target: normalizedTarget, requestToken: requestToken)
    }

    private func startTranslation(text: String, source: String, target: String, requestToken: Int) {
        let box = TranslationCompletionBox(
            controller: self,
            client: engineClient,
            changeCount: NSPasteboard.general.changeCount,
            sessionGeneration: translationGeneration,
            requestToken: requestToken
        )
        showModeToast("翻譯中… \(TranslationSupport.displayName(for: source)) → \(TranslationSupport.displayName(for: target))")

        Task.detached(priority: .userInitiated) {
            let result = await SystemTranslationService.translate(text: text, source: source, target: target)
            DispatchQueue.main.async {
                let superseded = YabomishInputController._translationRequestToken != box.requestToken
                guard let controller = box.controller else {
                    // Controller released while translating: only write the
                    // clipboard if nobody superseded the request and the user
                    // has not copied something newer.
                    if !superseded, !IsSecureEventInputEnabled(),
                       case .success(let translated) = result,
                       NSPasteboard.general.changeCount == box.changeCount {
                        YabomishInputController.putTranslationOnClipboard(translated)
                    }
                    return
                }
                controller.finishTranslation(result, box: box, source: source, target: target)
            }
        }
    }

    private func finishTranslation(_ result: Result<String, TranslationError>,
                                   box: TranslationCompletionBox,
                                   source: String,
                                   target: String) {
        // A newer ,,TR request owns the result slot; drop this result silently.
        guard Self._translationRequestToken == box.requestToken else { return }
        // Secure input can begin while translation is in flight; never insert
        // or overwrite anything in that state.
        guard !IsSecureEventInputEnabled() else { return }
        switch result {
        case .failure(let error):
            showModeToast(error.toastMessage)
        case .success(let text):
            let sameClient = box.client.map { engineClient === $0 } ?? false
            let stale = translationGeneration != box.sessionGeneration
                || Self.activeSession !== self
                || !sameClient
            if stale || !engine.composing.isEmpty {
                if NSPasteboard.general.changeCount == box.changeCount {
                    Self.putTranslationOnClipboard(text)
                    showModeToast(stale ? "焦點已切換：翻譯結果已放入剪貼簿"
                                        : "組字中：翻譯結果已放入剪貼簿")
                } else {
                    showModeToast("翻譯完成，但剪貼簿已變更，未貼上")
                }
                return
            }
            showModeToast("已翻譯：\(TranslationSupport.displayName(for: source)) → \(TranslationSupport.displayName(for: target))")
            engineDidPasteText(text)
        }
    }

    private static func putTranslationOnClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
