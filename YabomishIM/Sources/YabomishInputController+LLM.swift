import Cocoa
import InputMethodKit

// LLM 指令模組(,,AI/,,PR/preset/runFM/runAI)的 controller adapter。
// 整區 #if !MINIMAL 編譯期剔除:nano 離線承諾,不編入可達網路或 spawn 行程的 LLM 路徑。
// 實際狀態與流程在 LLMCommandCoordinator。

#if !MINIMAL
extension YabomishInputController: LLMCommandHost {
    func llmCommandPlayErrorSound() {
        SoundEffectPlayer.shared.playError()
    }
    // variant-matrix llm-commands: LLM 浮窗/preset/runFM/runAI 家族整區編譯期剔除——
    // nano 離線承諾,不編入可達網路或 spawn 行程的 LLM 路徑(protocol 有預設 no-op)。
    var llmGeneration: Int {
        get { llmCommand.llmGeneration }
        set { llmCommand.llmGeneration = newValue }
    }

    /// `,,AI` 裸指令：開獨立浮動輸入窗（Enter 送出）。
    func engineDidOpenLLMPrompt(prefill: String, ai: CommaCommandRunner.PresetAI?) {
        llmCommand.engineDidOpenLLMPrompt(prefill: prefill, ai: ai, host: self)
    }

    /// `,,PR` 裸指令：開 preset 選擇器。
    func engineDidOpenPresetPicker(_ items: [(key: String, name: String, prompt: String, ai: CommaCommandRunner.PresetAI?)]) {
        llmCommand.engineDidOpenPresetPicker(items, host: self)
    }

    /// `,,AI<prompt>`（protocol 入口）。
    func engineDidRequestLLM(_ prompt: String) {
        llmCommand.engineDidRequestLLM(prompt, host: self)
    }
}
#endif  // !MINIMAL (llm-commands)
