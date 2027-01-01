import Foundation

/// Platform-independent input engine extracted from YabomishInputController.
/// The keyboard view controller calls methods here; the engine calls back via delegate.
protocol InputEngineDelegate: AnyObject {
    func engineDidUpdateComposing(_ text: String)
    func engineDidUpdateCandidates(_ candidates: [String])
    func engineDidCommit(_ text: String)
    func engineDidCommitPair(_ left: String, _ right: String)
    func engineDidClearComposing()
    func engineDidShowToast(_ text: String)
    /// 明確失敗提示：與 engineDidShowToast 相同文字，平台可額外播放可選錯誤音效。
    /// 預設轉呼叫 engineDidShowToast，保持 mock／其他平台相容。
    func engineDidShowErrorToast(_ text: String)
    /// 模式切換／進出特殊模式的 HUD 提示；平台端可另行以「顯示模式提示」開關 gating。
    /// 預設轉呼叫 engineDidShowToast，保持既有平台與測試相容。
    func engineDidShowModeHint(_ text: String)
    func engineDidShowCodeHint(_ text: String, duration: Double)
    /// 本機 deterministic 輸入校訂提示（#89）；預設沿用 code hint 平台路徑。
    func engineDidShowProofHint(_ text: String, duration: Double)
    func engineDidDeleteBack()
    func engineDidSuggest(_ suggestions: [String])
    /// AFM 背景補全請求（context = 最近送出文字）；platform 端 debounce 1.2s 後呼叫模型，完成時組字仍空才回 engineDidSuggest。預設 no-op。
    func engineDidAFMSuggest(context: String)
    /// `,,AFM<文字>` / `,,AFMR`：設定/清除會話級 AFM 語境（空字串 = 回預設）；platform 記憶體保存，deactivate 失效。預設 no-op。
    func engineDidAFMSetStyle(_ text: String)
    func engineDidPasteText(_ text: String)
    /// `,,AI <prompt>`：請平台非同步呼叫本機 LLM（macOS: /usr/bin/fm respond）。
    /// engine 不等待；完成後平台自行 commit 或 fallback 到剪貼簿。
    /// 預設實作為 no-op（iOS/Android 未支援時安全忽略）。
    func engineDidRequestLLM(_ prompt: String)
    /// `,,AI` 裸指令：請平台開獨立 prompt 輸入窗（inline 組字只能收 ASCII，
    /// 中文 prompt 需要真正的 text field）。`prefill` 為預填內容（preset 樣板；
    /// 平台端負責 {clip} 剪貼簿取代）。`ai` 為該 preset 的 AI 來源覆寫（可 nil）。
    /// 預設 no-op。
    func engineDidOpenLLMPrompt(prefill: String, ai: CommaCommandRunner.PresetAI?)
    /// `,,TR`：請平台用系統翻譯把剪貼簿文字翻成 target 語言（macOS 26+）。
    func engineDidRequestTranslation(target: String)
    /// `,,VA`：剪貼簿無文字但有圖片時，請平台以 Vision OCR 辨識後沿用貼上流程。
    func engineDidRequestClipboardOCR()
    /// `,,PR` 裸指令：請平台開 preset 選擇器（非互動預設 no-op）。
    func engineDidOpenPresetPicker(_ items: [(key: String, name: String, prompt: String, ai: CommaCommandRunner.PresetAI?)])
    /// `,,RP`：固定窗歸位——重置水平對齊為中央、垂直偏移回預設,並立即重排。
    /// 預設 no-op（無固定窗的平台安全忽略）。
    func engineDidRepositionPanel()
    /// `,,P`：請平台開自己的偏好設定 app（stable↔dev 由平台依 bundle ID 判斷）。
    func engineDidOpenPrefs()
}
extension InputEngineDelegate {
    func engineDidShowErrorToast(_ text: String) { engineDidShowToast(text) }
    func engineDidShowModeHint(_ text: String) { engineDidShowToast(text) }
    func engineDidAFMSuggest(context: String) {}
    func engineDidAFMSetStyle(_ text: String) {}
    func engineDidRequestLLM(_ prompt: String) {}
    func engineDidOpenLLMPrompt(prefill: String, ai: CommaCommandRunner.PresetAI?) {}
    func engineDidRequestTranslation(target: String) {}
    func engineDidRequestClipboardOCR() {}
    func engineDidOpenPresetPicker(_ items: [(key: String, name: String, prompt: String, ai: CommaCommandRunner.PresetAI?)]) {}
    func engineDidRepositionPanel() {}
    func engineDidOpenPrefs() {}
    func engineDidShowProofHint(_ text: String, duration: Double) { engineDidShowCodeHint(text, duration: duration) }
}
