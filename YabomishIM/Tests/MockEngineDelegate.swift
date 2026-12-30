import Foundation

class MockEngineDelegate: InputEngineDelegate {
    var composingUpdates: [String] = []
    var candidateUpdates: [[String]] = []
    var commits: [String] = []
    var commitPairs: [(String, String)] = []
    var clearCount = 0
    var toasts: [String] = []
    var modeHints: [String] = []
    var deleteBackCount = 0
    var suggestions: [[String]] = []
    var pastedTexts: [String] = []
    var codeHints: [String] = []
    var llmPrompts: [String] = []
    var translationTargets: [String] = []
    var ocrRequests = 0
    var proofreadRequests = 0
    var afmContexts: [String] = []

    func engineDidUpdateComposing(_ text: String) { composingUpdates.append(text) }
    func engineDidUpdateCandidates(_ candidates: [String]) { candidateUpdates.append(candidates) }
    func engineDidCommit(_ text: String) { commits.append(text) }
    func engineDidCommitPair(_ left: String, _ right: String) { commitPairs.append((left, right)) }
    func engineDidClearComposing() { clearCount += 1 }
    func engineDidShowToast(_ text: String) { toasts.append(text) }
    func engineDidShowModeHint(_ text: String) {
        modeHints.append(text)
        engineDidShowToast(text)
    }
    func engineDidShowCodeHint(_ text: String, duration: Double) { codeHints.append(text) }
    func engineDidDeleteBack() { deleteBackCount += 1 }
    func engineDidSuggest(_ suggestions: [String]) { self.suggestions.append(suggestions) }
    func engineDidPasteText(_ text: String) { pastedTexts.append(text) }
    /// preset 樣板展開後請平台開輸入窗：記錄 prefill（{input} 已代入、{clip} 尚未代換）
    func engineDidOpenLLMPrompt(prefill: String, ai: CommaCommandRunner.PresetAI?) { llmPrompts.append(prefill) }
    func engineDidRequestTranslation(target: String) { translationTargets.append(target) }
    func engineDidRequestClipboardOCR() { ocrRequests += 1 }
    func engineDidRequestProofread() { proofreadRequests += 1 }
    func engineDidAFMSuggest(context: String) { afmContexts.append(context) }

    func reset() {
        composingUpdates = []; candidateUpdates = []; commits = []
        commitPairs = []; clearCount = 0; toasts = []; modeHints = []; deleteBackCount = 0; suggestions = []
        llmPrompts = []
        translationTargets = []
        ocrRequests = 0
        proofreadRequests = 0
        afmContexts = []
    }
 }
