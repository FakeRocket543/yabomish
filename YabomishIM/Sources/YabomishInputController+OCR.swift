import Carbon
import Cocoa

#if os(macOS)
private enum ClipboardOCROutcome: Sendable {
    case success(String)
    case failure(String)
}

/// Main-thread completion context for a background Vision request.
private final class OCRCompletionBox: @unchecked Sendable {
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
#endif

extension YabomishInputController {
    /// Session generation, bumped on activate/deactivate (same contract as
    /// translation and LLM).
    private static var _ocrGeneration = 0
    var ocrGeneration: Int {
        get { Self._ocrGeneration }
        set { Self._ocrGeneration = newValue }
    }

    /// Request token, bumped at every `,,VA` OCR entry even when validation
    /// fails, so a newer clipboard command supersedes an obsolete in-flight
    /// Vision job instead of letting it paste later.
    private static var _ocrRequestToken = 0

    /// `,,VA` fallback when the pasteboard has no plain text but does have an
    /// image. Capture the image on the main thread, run Vision off-main, then
    /// apply the same simplified→traditional/Taiwan-terms conversion as text.
    func engineDidRequestClipboardOCR() {
        #if os(macOS)
        Self._ocrRequestToken += 1
        let requestToken = Self._ocrRequestToken
        guard !IsSecureEventInputEnabled() else {
            showModeToast("安全輸入期間不辨識圖片")
            return
        }
        let changeCount = NSPasteboard.general.changeCount
        guard let image = ClipboardProcessor.clipboardImage() else {
            showModeToast("剪貼簿沒有可辨識的圖片")
            return
        }
        let box = OCRCompletionBox(
            controller: self,
            client: engineClient,
            changeCount: changeCount,
            sessionGeneration: ocrGeneration,
            requestToken: requestToken
        )
        showModeToast("圖片文字辨識中…")

        DispatchQueue.global(qos: .userInitiated).async {
            let outcome: ClipboardOCROutcome
            switch ClipboardOCR.recognizeText(in: image) {
            case .success(let text): outcome = .success(text)
            case .failure(let error): outcome = .failure(error.localizedDescription)
            }
            DispatchQueue.main.async {
                let superseded = YabomishInputController._ocrRequestToken != box.requestToken
                guard let controller = box.controller else {
                    if !superseded, !IsSecureEventInputEnabled(),
                       case .success(let raw) = outcome {
                        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty,
                           NSPasteboard.general.changeCount == box.changeCount {
                            YabomishInputController.putOCRTextOnClipboard(
                                ClipboardProcessor.autoConvert(trimmed).text)
                        }
                    }
                    return
                }
                controller.finishClipboardOCR(outcome, box: box)
            }
        }
        #else
        showModeToast("圖片文字辨識僅支援 macOS")
        #endif
    }

    #if os(macOS)
    private func finishClipboardOCR(_ outcome: ClipboardOCROutcome, box: OCRCompletionBox) {
        guard Self._ocrRequestToken == box.requestToken else { return }
        guard !IsSecureEventInputEnabled() else { return }
        switch outcome {
        case .failure(let message):
            showModeToast("OCR 失敗：\(message)")
        case .success(let raw):
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                showModeToast("圖片中沒有辨識到文字")
                return
            }
            let auto = ClipboardProcessor.autoConvert(trimmed)
            let sameClient = box.client.map { engineClient === $0 } ?? false
            let stale = ocrGeneration != box.sessionGeneration
                || Self.activeSession !== self
                || !sameClient
            let clipboardChanged = NSPasteboard.general.changeCount != box.changeCount
            if stale || clipboardChanged || !engine.composing.isEmpty {
                if clipboardChanged {
                    showModeToast("OCR 完成，但剪貼簿已變更，未貼上")
                } else {
                    Self.putOCRTextOnClipboard(auto.text)
                    showModeToast(stale ? "焦點已切換：OCR 結果已放入剪貼簿"
                                        : "組字中：OCR 結果已放入剪貼簿")
                }
                return
            }
            showModeToast("OCR：\(auto.action.toast)")
            engineDidPasteText(auto.text)
        }
    }

    private static func putOCRTextOnClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    #endif
}
