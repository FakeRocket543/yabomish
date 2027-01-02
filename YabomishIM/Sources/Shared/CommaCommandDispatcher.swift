import Foundation

/// Host context for `CommaCommandDispatcher`.
///
/// `InputEngine` owns shared input state (composing/candidates/modes) and exposes
/// only the transitions the dispatcher needs. Keeping these as explicit methods
/// preserves the original callback order while moving command precedence and
/// branch logic out of the engine state machine.
protocol CommaCommandHost: AnyObject {
    var delegate: InputEngineDelegate? { get }
    var cinTable: CINTable { get }
    var freqTracker: FreqTracker { get }
    var currentModeLabel: String { get }
    /// Injected prefs.afmSuggest (distinct from the static toggle `,,FM` flips).
    var commaAFMSuggestEnabled: Bool { get }
    func commaOutputText(_ text: String) -> String
    func commaRecordCommitForAFM(_ text: String)
    func commaMaybeTriggerAFM()
    func commaSetInputMode(_ mode: InputEngine.InputMode)
    func commaApplyInputMode(_ mode: InputEngine.InputMode) -> String
    func commaEnterPinMode()
    func commaToggleZhuyinMode() -> Bool
    func commaFinishDisablingZhuyin()
    var commaIsPinyinMode: Bool { get }
    var commaIsPinyinSimplified: Bool { get }
    var commaCommandLeader: String { get }
    func commaEnterPinyinMode(simplified: Bool)
    func commaExitPinyinMode()
    func commaNotifyCandidates()
    func commaClearCandidatesAndNotify()
    func commaToggleSameSoundMode() -> Bool
}

extension CommaCommandHost {
    var commaCommandLeader: String { ",," }
}

/// Focused `,,` command dispatcher extracted from `InputEngine`.
///
/// `InputEngine._dispatchCommaCommand()` keeps the thin wrapper that captures
/// the raw buffer and resets composing state before handing off here. All
/// dispatch work runs synchronously inside `InputEngine`'s recursive lock.
final class CommaCommandDispatcher {
    private unowned let host: CommaCommandHost

    private var delegate: InputEngineDelegate? { host.delegate }

    init(host: CommaCommandHost) {
        self.host = host
    }

    func dispatch(raw: String) {
        let cmd = raw.lowercased()
        // `,,TR` 家族先於自訂條目與其他分支：`,,TR` 用設定值，`,,TR<lang>` 用本次指定語言。
        if cmd == "tr" || cmd.hasPrefix("tr") {
            if cmd == "tr" {
                delegate?.engineDidRequestTranslation(target: YabomishPrefs.translationTargetLanguage)
            } else {
                let suffix = String(raw.dropFirst(2))
                if let target = TranslationSupport.commandTarget(for: suffix,
                                                                 customCommands: YabomishPrefs.translationCustomCommands) {
                    delegate?.engineDidRequestTranslation(target: target)
                } else {
                    delegate?.engineDidShowToast("未知翻譯目標：,,\(raw.uppercased())（內建：\(TranslationSupport.commandTargetHint)；自定義別名請到 設定 → 翻譯）")
                }
            }
            return
        }
        // 完整自訂名優先（只對 pr、ai 前綴）：commands.json 精確命中 text／shell／open／hermes 條目時，
        // 先於下面的 pr、ai 分支派送（例如 text 條目 prod）。內建碼、模式碼與 x、unpin 家族仍先於自訂條目，
        // 判斷見 CommaCommandRunner.customOverridesBuiltin。
        if CommaCommandRunner.customOverridesBuiltin(cmd) {
            if !dispatchExecutableEntry(cmd) {
                delegate?.engineDidShowToast("指令 ,,\(cmd.uppercased()) 格式錯誤")
            }
            return
        }
        #if !MINIMAL
        // ,,PR → prompt preset 選擇器；,,PR<key><input> 直接解析 preset。
        // 注意要先於 ,,AI 判斷（"pr…" 不含 "ai" 前綴，但順序可讀性為重），
        // 也先於 ,,P（cmd=="p" 是精確比對，不衝突）。
        // variant-matrix llm-commands: nano 離線承諾,LLM/preset/AFM 語境家族編譯期剔除。
        if cmd.hasPrefix("pr") {
            let sub = String(raw.dropFirst(2))
            if sub.isEmpty {
                delegate?.engineDidOpenPresetPicker(CommaCommandRunner.presets)
            } else if let hit = CommaCommandRunner.resolvePreset(sub),
                      let template = hit.command.prompt {
                let filled = template.replacingOccurrences(of: "{input}",
                                                         with: hit.rest.trimmingCharacters(in: .whitespaces))
                delegate?.engineDidOpenLLMPrompt(prefill: filled, ai: hit.command.ai)
            } else {
                // 未知碼 → 開選單當 fallback（比吐一行錯誤有用——清單本身就是答案）
                delegate?.engineDidShowToast("無此 preset：\(sub)")
                delegate?.engineDidOpenPresetPicker(CommaCommandRunner.presets)
            }
            return
        }
        // ,,AFMR / ,,AFM<文字>：會話級 AFM 語境（platform 記憶體保存，deactivate 失效）。
        // inline 組字只能收 ASCII，中文語境需以 ,,AFM 開窗輸入（見 engineDidOpenLLMPrompt 路徑之外的專用提示）。
        if cmd == "afmr" {
            // AFM 未開啟時明確提示（不靜默重置——,,AFMR 在未啟用時本無效果，toast 讓使用者知道要先去設定開啟）
            guard host.commaAFMSuggestEnabled else {
                delegate?.engineDidShowToast("AFM 未開啟（設定 → 聯想）"); return
            }
            delegate?.engineDidAFMSetStyle("")
            delegate?.engineDidShowToast("AFM 語境已回預設")
            return
        }
        if cmd.hasPrefix("afm") {
            guard host.commaAFMSuggestEnabled else {
                delegate?.engineDidShowToast("AFM 未開啟（設定 → 聯想）"); return
            }
            let inline = String(raw.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            if !inline.isEmpty {
                delegate?.engineDidAFMSetStyle(inline)
                delegate?.engineDidShowToast("AFM 語境：\(String(inline.prefix(20)))")
            } else {
                delegate?.engineDidShowToast("AFM 語境：打 ,,AFM<文字> 設定（中文請用浮動窗 ,,AI 路徑輸入後貼上），,,AFMR 回預設")
            }
            return
        }
        // ,,AI → 開獨立 prompt 浮動窗（可打中文，inline 組字只能收 ASCII）；
        // ,,AI<prompt> 保留直寫：有內容直接送、空內容開窗。
        if cmd.hasPrefix("ai") {
            let inline = String(raw.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            if !inline.isEmpty {
                // 生成中 toast 由 controller 端 showModeToast 發（mode-aware 文案），
                // 這裡不重複——會兩連閃。
                delegate?.engineDidRequestLLM(inline)
            } else {
                delegate?.engineDidOpenLLMPrompt(prefill: "", ai: nil)
            }
            return
        }
        #endif
        #if !MINIMAL
        let modeMap = CommaCommandHelp.modeMap
        #endif
        if cmd == "rs" { host.freqTracker.reset(); delegate?.engineDidShowToast("字頻已重置"); return }
        if cmd == "rp" {
            // 固定窗歸位中央:重置對齊/偏移偏好並立即重排（controller 端實作）
            delegate?.engineDidRepositionPanel()
            delegate?.engineDidShowToast("候選窗已歸位（中央）")
            return
        }
        if cmd == "lh" {
            let entries = host.freqTracker.recentLookups(limit: 20)
            guard !entries.isEmpty else {
                delegate?.engineDidShowToast("查字歷史：空白"); return
            }
            var lines = ["查字歷史（最近 \(entries.count) 筆，新→舊；,,RH 清除）"]
            for (i, e) in entries.enumerated() {
                lines.append("\(i + 1). \(e.char) \(e.code)" + (e.query.isEmpty ? "" : " ←\(e.query)"))
            }
            let dumpText = lines.joined(separator: "\n")
            delegate?.engineDidCommit(host.commaOutputText(dumpText))
            host.commaRecordCommitForAFM(dumpText)  // 多行傾倒含換行 → AFM 語境依規則清空
            return
        }
        if cmd == "rh" { host.freqTracker.clearLookups(); delegate?.engineDidShowToast("查字歷史已清除"); return }
        if cmd == "rl" {
            // 說明文字自始宣稱 ,,RL 可用；與 AppDelegate 的 reloadTables
            // 觀察者執行同一組重載（reload 已把編譯移到鎖外，不阻塞打字）
            host.cinTable.reload()
            CommaCommandRunner.reload()
            #if !MINIMAL
            UserSnippets.shared.reload()
            #endif
            let shellCount = CommaCommandRunner.shellCommandCount
            let skippedCount = CommaCommandRunner.skippedEntries.count
            var message = "已重載字表與自訂指令"
            if shellCount > 0 {
                message += "（\(shellCount) 個 shell 指令，輸入對應快捷碼才會執行）"
            } else if skippedCount > 0 {
                message += "（略過 \(skippedCount) 個無效條目）"
            }
            delegate?.engineDidShowToast(message)
            return
        }
        if cmd == "pin" {
            host.commaEnterPinMode()
            delegate?.engineDidShowToast("固定排序：輸入碼→選字→空白確認")
            return
        }
        if cmd.hasPrefix("unpin") {
            let arg = String(cmd.dropFirst(5))  // e.g. "unpina" → "a"
            if arg.isEmpty {
                delegate?.engineDidShowToast("用法：,,UNPIN + 碼（如 ,,UNPINa）")
            } else if host.freqTracker.pinnedChars(forCode: arg) != nil {
                host.freqTracker.unpin(code: arg)
                delegate?.engineDidShowToast("已解除 \(arg) 的固定排序")
            } else {
                delegate?.engineDidShowToast("\(arg) 無固定排序")
            }
            return
        }
        #if !MINIMAL
        if cmd == "sg" {
            let on = !YabomishPrefs.suggestEnabled
            YabomishPrefs.suggestEnabled = on
            YabomishPrefs.postPrefsChanged()
            delegate?.engineDidShowToast(on ? "聯想 ON" : "聯想 OFF"); return
        }
        if cmd == "fm" {
            let on = !YabomishPrefs.afmSuggest
            YabomishPrefs.afmSuggest = on
            YabomishPrefs.postPrefsChanged()
            delegate?.engineDidShowToast(on ? "AFM 補句 ON" : "AFM 補句 OFF")
            if on { host.commaMaybeTriggerAFM() }
            return
        }
        if cmd.hasPrefix("x") {
            let sub = String(cmd.dropFirst())
            if let result = ContextProfileCommands.dispatch(sub: sub) {
                if let mode = result.inputMode { host.commaSetInputMode(mode) }
                delegate?.engineDidShowToast(result.toast)
                return
            }
        }
        #endif
        // ── 剪貼簿處理 ,,v 系列 ──
        if cmd == "v" || cmd == "vt" || cmd == "vs" || cmd == "va" {
            guard let text = ClipboardProcessor.plainText(), !text.isEmpty else {
                #if os(macOS)
                if cmd == "va" && ClipboardProcessor.hasImage() {
                    delegate?.engineDidRequestClipboardOCR()
                    return
                }
                #endif
                delegate?.engineDidShowErrorToast("剪貼簿為空"); return
            }
            let result: String
            switch cmd {
            case "vt":  result = ClipboardProcessor.toTraditional(text)
            case "vs":  result = ClipboardProcessor.toSimplifiedWithTaiwanTerms(text)
            case "va":
                let auto = ClipboardProcessor.autoConvert(text)
                result = auto.text
                delegate?.engineDidShowToast(auto.action.toast)
            default:    result = text
            }
            delegate?.engineDidPasteText(result); return
        }
        if cmd == "c" { delegate?.engineDidShowToast(host.currentModeLabel); return }
        #if os(macOS)
        // ,,B/,,F：app 啟動歷史的前進後退（自有 MRU，比 Cmd+Tab 點按強，零權限）
        if cmd == "b" {
            let name = AppSwitchTracker.shared.back()
            delegate?.engineDidShowToast(name != nil ? "→ \(name!)" : "無更早的 app 記錄")
            return
        }
        if cmd == "f" {
            let name = AppSwitchTracker.shared.forward()
            delegate?.engineDidShowToast(name != nil ? "→ \(name!)" : "已是最近切換的 app")
            return
        }
        #endif
        if cmd == "p" {
            // 偏好程式路徑由平台解析（macOS: stable↔dev prefs app）；
            // 集中走 delegate，跟選單「偏好設定⋯」共用同一條路。
            delegate?.engineDidOpenPrefs()
            return
        }
        #if !MINIMAL
        // variant-matrix zhuyin-input: nano 單一嘸蝦米焦點,注音模式編譯期剔除。
        if cmd == "zh" {
            let active = host.commaToggleZhuyinMode()
            delegate?.engineDidShowModeHint(active ? "注" : host.currentModeLabel)
            if !active { host.commaFinishDisablingZhuyin() }
            return
        }
        #endif
        if cmd == "h" {
            #if MINIMAL
            let suggestCommands = false
            #else
            let suggestCommands = true
            #endif
            let helpText = CommaCommandHelp.helpText(suggestCommands: suggestCommands, commandLeader: host.commaCommandLeader)
            delegate?.engineDidCommit(helpText)
            host.commaRecordCommitForAFM(helpText)  // 多行說明含換行 → AFM 語境依規則清空
            return
        }
        #if !MINIMAL
        // variant-matrix pinyin-input: 拼音模式編譯期剔除。
        if cmd == "pys" || cmd == "pyt" {
            let simplified = (cmd == "pys")
            let entering = !host.commaIsPinyinMode || simplified != host.commaIsPinyinSimplified
            if entering {
                host.commaEnterPinyinMode(simplified: simplified)
                host.commaNotifyCandidates()
                delegate?.engineDidShowModeHint(simplified ? "拼簡" : "拼繁")
            } else {
                host.commaExitPinyinMode()
                host.commaNotifyCandidates()
                delegate?.engineDidClearComposing()
                delegate?.engineDidShowModeHint(host.currentModeLabel)
            }
            return
        }
        #endif
        #if !MINIMAL
        // variant-matrix same-sound: 同音字模式(依賴 ZhuyinLookup)編譯期剔除。
        if cmd == "to" {
            let active = host.commaToggleSameSoundMode()
            if active {
                delegate?.engineDidClearComposing()
                delegate?.engineDidShowModeHint("同音字模式：打碼送字後列同音字")
            } else {
                delegate?.engineDidClearComposing()
                host.commaClearCandidatesAndNotify()
                delegate?.engineDidShowModeHint(host.currentModeLabel)
            }
            return
        }
        #endif
        // ── 模式碼 t/s/sp/sl/ts/st/j：先於 commands.json 與 preset。
        // 自訂條目無法覆蓋：text 條目 t 不會蓋掉 ,,T，preset s 不會吃掉 ,,SP。
        #if !MINIMAL
        // variant-matrix input-modes-7: 七模式切換編譯期剔除(nano 單一模式)。
        if let mode = modeMap[cmd] {
            let label = host.commaApplyInputMode(mode)
            delegate?.engineDidShowModeHint(label)
            return
        }
        #endif
        // ── 外部指令 commands.json 的 text／shell／open／hermes：不以 x、unpin 開頭的非保留名稱已在早期分派處理。
        // MINIMAL 編譯沒有 x 家族內建，x 開頭的同名條目在這裡派送（完整版的 x 分支一律先回傳，走不到這裡）。
        if !CommaCommandRunner.isReservedToken(cmd), CommaCommandRunner.isExecutableEntry(cmd) {
            if !dispatchExecutableEntry(cmd) {
                delegate?.engineDidShowToast("指令 ,,\(cmd.uppercased()) 格式錯誤")
            }
            return
        }
        #if !MINIMAL
        // ── 這裡只剩 preset 型別：,,IG 或 ,,IG〈補打〉，最長 key 前綴比對、殘餘代入 {input}。
        // 保留字不做前綴比對，preset "s" 不會吃掉 ,,SP。
        // variant-matrix llm-commands: preset fallback 亦屬 LLM 家族,編譯期剔除。
        // 摘要家族（sum/tw/us/jp）即使尚未匯入 commands.json，也以內建 prompt 提供；
        // 匯入範本或手動建立同名 preset 後，下面的 preset 分支優先使用使用者版本。
        if !CommaCommandRunner.isReservedToken(cmd),
           AIConfigValidation.summaryTemplateKeys.contains(cmd),
           CommaCommandRunner.commands[cmd] == nil,
           let preset = AIConfigValidation.defaultPresets.first(where: { $0.key == cmd }) {
            let filled = preset.prompt.replacingOccurrences(of: "{input}", with: "")
            delegate?.engineDidOpenLLMPrompt(prefill: filled, ai: nil)
            return
        }
        if !CommaCommandRunner.isReservedToken(cmd),
           let hit = CommaCommandRunner.resolvePreset(cmd),
           let template = hit.command.prompt {
            let filled = template.replacingOccurrences(
                of: "{input}", with: hit.rest.trimmingCharacters(in: .whitespaces))
            delegate?.engineDidOpenLLMPrompt(prefill: filled, ai: hit.command.ai)
            return
        }
        #endif
        // 指令存在但殘缺（preset 缺 prompt、未知型別）→ 報錯
        if !CommaCommandRunner.isReservedToken(cmd), CommaCommandRunner.commands[cmd] != nil {
            delegate?.engineDidShowToast("指令 ,,\(cmd.uppercased()) 格式錯誤"); return
        }
        delegate?.engineDidShowToast("未知命令 ,,\(cmd.uppercased())\n輸入 ,,H 查看說明")
    }

    /// commands.json 的 text／shell／open／hermes 條目派送。回傳 false 表示條目殘缺，由呼叫端報錯。
    private func dispatchExecutableEntry(_ cmd: String) -> Bool {
        if let expanded = CommaCommandRunner.expandText(cmd) {
            delegate?.engineDidCommit(expanded)
            return true
        }
        return CommaCommandRunner.tryExecute(cmd, toast: { [weak self] msg in
            DispatchQueue.main.async {
                guard let self else { return }
                self.host.delegate?.engineDidShowToast(msg)
            }
        }, error: { [weak self] msg in
            DispatchQueue.main.async {
                guard let self else { return }
                self.host.delegate?.engineDidShowErrorToast(msg)
            }
        }, deliver: { [weak self] text in
            DispatchQueue.main.async {
                guard let self else { return }
                self.host.delegate?.engineDidPasteText(text)
            }
        })
    }
}
