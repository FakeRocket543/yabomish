#if canImport(FoundationModels)
import FoundationModels
#endif
import Cocoa
import InputMethodKit

/// AFM 停頓補全（自動成句）與 IMK controller 之間的最小介面。
/// 協調器只透過 host 操作引擎／候選窗與取得 session 狀態，不強持 controller。
protocol AFMCompletionHost: AnyObject {
    var engine: InputEngine { get }
    var panel: CandidatePanel { get }
    var engPrefix: String { get }
    var isActiveSession: Bool { get }
    func engineDidSuggest(_ suggestions: [String])
}

/// AFM 停頓補全（自動成句）的 per-instance 狀態與流程——自 YabomishInputController 拆出。
/// 與 engine 同為 per-client 生命週期；僅 generation 保持靜態，作為跨 session 作廢計數——
/// 任一 session 的啟用／停用 bump 後，其他 session 的在途 completion 皆因 gen 不符而失效。
final class AFMCompletionCoordinator {
    /// 會話級 AFM 語境（`,,AFM<文字>` 設定；deactivate 清除，不落盤）。
    var sessionStyle: String? = nil
    /// 跨 session 作廢計數（static 全 app 共享；原 `YabomishInputController._afmGen`）。
    static var generation = 0
    var pendingWork: DispatchWorkItem?
    /// 最近一次 AFM 建議（供退格至空 re-arm，不重呼模型）；30 秒過期。
    var lastSuggestion: String?
    var lastContext: String = ""
    var lastTime: Date = .distantPast
    /// 快取建議產生時的目標語言（英文模式／英文語境尾巴）；模式切換時防舊語言 re-arm。
    var lastEnglish = false
    /// AFM ghost 顯示計時器（afmDisplayTimeout 秒後自動清除；0=不清除）。
    var dismissWork: DispatchWorkItem?
    /// 候選窗目前顯示的是 AFM ghost（非組字候選）——任何按鍵活動即消滅；
    /// 僅 complete26／rearm 顯示點設 true，dismiss／接受／新組字時清。
    var ghostVisible = false

    // MARK: - AFM background completion (macOS-only, default off)

    /// 作廢全部在途 AFM 結果並清本實例狀態（activate／deactivate 兩路徑共用）。
    /// bumpGen=false：過期 deactivate 分支用——本實例工作照樣取消、狀態照樣清，
    /// 但不動全域 gen（否則遲到的 stale deactivate 會誤殺「新」session 已在途的 completion；
    /// 本實例 completion 反正被 activeSession 相同守衛擋下，不需靠 gen）。
    func invalidate(bumpGen: Bool = true) {
        if bumpGen { Self.generation += 1 }
        pendingWork?.cancel(); pendingWork = nil
        dismissWork?.cancel(); dismissWork = nil
        lastSuggestion = nil; lastContext = ""; lastTime = .distantPast
        lastEnglish = false
        sessionStyle = nil
        ghostVisible = false
    }

    /// 只取消在途補全與顯示中的 ghost，不动 sessionStyle／re-arm 快取（供 `,,FIX` 搶占面板前使用）。
    func cancelPending() {
        Self.generation += 1
        pendingWork?.cancel(); pendingWork = nil
        dismissWork?.cancel(); dismissWork = nil
        ghostVisible = false
    }

    /// 消滅顯示中的 AFM ghost：清候選、關候選窗、停計時、清旗標。
    /// 刻意不動 lastSuggestion／lastContext 快取——退格 re-arm 的
    /// 恢復設計保留；timeout 到點的清除則連快取一併殺（見 scheduleGhostDismiss）。
    func dismissGhost(host: AFMCompletionHost) {
        dismissWork?.cancel(); dismissWork = nil
        guard ghostVisible else { return }
        ghostVisible = false
        host.engine.clearCandidates()
        host.panel.hide()
    }

    /// 顯示點計時：afmDisplayTimeout 秒後自動清除 ghost（0=不清除）。
    /// timeout 到點視為「生命週期結束」——連 re-arm 快取一併殺，
    /// 否則退格能復活一個已過期的 ghost，與使用者預期矛盾。
    private func scheduleGhostDismiss(host: AFMCompletionHost) {
        dismissWork?.cancel(); dismissWork = nil
        let timeout = YabomishPrefs.afmDisplayTimeout
        guard timeout > 0 else { return }
        let work = DispatchWorkItem { [weak self, weak host] in
            guard let self, let host, self.ghostVisible else { return }
            self.lastSuggestion = nil; self.lastContext = ""; self.lastTime = .distantPast
            self.lastEnglish = false
            self.dismissGhost(host: host)
        }
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)
    }

    /// AFM 模式閘：英數模式預設排除;afmInEnglishMode(POC opt-in)開啟時放行。
    private func modeAllowed(host: AFMCompletionHost) -> Bool {
        !host.engine.isEnglishMode || YabomishPrefs.afmInEnglishMode
    }

    /// 中英模式切換：AFM 語言跟隨模式。作廢在途／快取、清掉舊語言 ghost，
    /// 保留 sessionStyle；有語境時以新模式重新排程（停頓後出新建議）。
    func handleInputModeChanged(host: AFMCompletionHost) {
        #if canImport(FoundationModels)
        if ghostVisible { dismissGhost(host: host) }
        pendingWork?.cancel(); pendingWork = nil
        dismissWork?.cancel(); dismissWork = nil
        Self.generation += 1
        lastSuggestion = nil; lastContext = ""; lastTime = .distantPast
        lastEnglish = false
        guard host.isActiveSession, YabomishPrefs.afmSuggest,
              !IsSecureEventInputEnabled(), host.engine.composing.isEmpty, host.engPrefix.isEmpty else { return }
        let context = host.engine.afmContextText
        guard !context.isEmpty else { return }
        engineDidAFMSuggest(context: context, host: host)
        #endif
    }

    func engineDidAFMSuggest(context: String, host: AFMCompletionHost) {
        #if canImport(FoundationModels)
        guard YabomishPrefs.afmSuggest, !context.isEmpty else { return }
        guard host.isActiveSession else { return }
        // Secure Event Input（密碼欄）：語境即密碼本文，不送模型、不排程、不顯示面板；
        // bump gen 並取消本實例在途工作，連同進場前排程的 completion 一併作廢。
        if IsSecureEventInputEnabled() {
            Self.generation += 1; pendingWork?.cancel(); pendingWork = nil; return
        }
        DebugLog.log("AFM recv ctx='\(context.suffix(24))' modeAllowed=\(modeAllowed(host: host)) active=\(host.isActiveSession)")
        guard modeAllowed(host: host) else { return }
        let promptCtx = String(context.suffix(64))
        let english = AFMLanguage.targetEnglish(inputModeEnglish: host.engine.isEnglishMode, context: promptCtx)
        Self.generation += 1
        let gen = Self.generation
        pendingWork?.cancel()
        // 不在此清 lastSuggestion：re-arm 顯示最近成功建議直到新成功覆寫或過期（30s 閘門在 afmRearmIfNeeded）
        let work = DispatchWorkItem { [weak self, weak host] in
            guard let self, let host else { return }
            Task { await self.complete(gen: gen, context: promptCtx, english: english, host: host) }
        }
        pendingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + YabomishPrefs.afmPauseSeconds, execute: work)
        #endif
    }

    func engineDidAFMSetStyle(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        sessionStyle = trimmed.isEmpty ? nil : String(trimmed.prefix(60))
    }

    /// 語境尾端連續 ASCII 段（字母/數字/空白/標點）：高熵混串觸發模型護欄時的降級重試語境。
    /// 「我yabomish type ix」→「type ix」；純中文語境回空串（無尾段可降級）。
    private static func trailingASCIIRun(_ s: String) -> String {
        var run = ""
        for ch in s.reversed() {
            guard ch.isASCII else { break }
            run.insert(ch, at: run.startIndex)
        }
        return run.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 模型 meta 回應過濾：拒答/自我介紹不是續寫，當空處理（實測漏出：
    /// 「我無法回應此要求」「我是一個由 Apple 研發的基礎模型」)。
    private static func isAFMMetaResponse(_ text: String) -> Bool {
        let metaPatterns = [
            "我無法", "我不能", "作為一個", "作為AI", "我是一個", "Apple 研發", "Apple研發",
            "I cannot", "I can't", "I'm sorry", "I am sorry", "as an AI",
        ]
        for p in metaPatterns where text.contains(p) { return true }
        return false
    }

    /// AFM 續寫截斷：中文 12 字元直切(原行為);英文 40 字元內切齊詞界——
    /// 硬切會斷字(「omniome om h」),回退到最後空白;無空白(單長字)才硬切。
    private static func capAFMContinuation(_ text: String, english: Bool) -> String {
        if !english { return String(text.prefix(12)) }
        guard text.count > 40 else { return text }
        let head = String(text.prefix(40))
        if let lastSpace = head.lastIndex(of: " "), lastSpace > head.startIndex {
            return String(head[..<lastSpace])
        }
        return head
    }

    @MainActor
    private func complete(gen: Int, context: String, english: Bool, host: AFMCompletionHost) async {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) { await complete26(gen: gen, context: context, english: english, host: host) }
        #endif
    }
    // (complete26 is @available(macOS 26.0)-gated at its declaration below)

    @MainActor
    @available(macOS 26.0, *)
    private func complete26(gen: Int, context: String, english: Bool, host: AFMCompletionHost) async {
        #if canImport(FoundationModels)
        DebugLog.log("AFM c26 enter gen=\(gen)/\(Self.generation) active=\(host.isActiveSession) compEmpty=\(host.engine.composing.isEmpty) mode=\(modeAllowed(host: host)) pfx='\(host.engPrefix)' afm=\(YabomishPrefs.afmSuggest) english=\(english)")
        guard gen == Self.generation, host.isActiveSession, host.engine.composing.isEmpty,
              modeAllowed(host: host), host.engPrefix.isEmpty, !IsSecureEventInputEnabled(), YabomishPrefs.afmSuggest else { return }
        let model = SystemLanguageModel.default
        DebugLog.log("AFM model availability=\(model.availability)")
        guard model.availability == .available else { return }
        do {
            let nextMode = YabomishPrefs.afmNextSentence
            let baseInstr: String
            if english {
                baseInstr = nextMode
                    ? "You MUST respond in English only (ASCII Latin letters; never Chinese characters or CJK). Suggest the opening of the next sentence in English. Output only the suggestion, no explanation, no line breaks, at most 8 words."
                    : "You MUST respond in English only (ASCII Latin letters; never Chinese characters or CJK). Continue the text in English. Output only the continuation, no explanation, no line breaks, at most 8 words."
            } else {
                baseInstr = nextMode
                    ? "你只建議下一句的開頭（繁體中文，銜接前文），不加解釋，不換行，最多 12 字，只輸出建議部分。"
                    : "你只續寫最後一段繁體中文，不加解釋，不換行，最多 12 字，只輸出續寫部分。"
            }
            let stylePrefix = sessionStyle.map { "\($0)。 " } ?? ""
            let session = LanguageModelSession(model: model, instructions: stylePrefix + baseInstr)
            let maxTokens = english ? 24 : 12
            let respContent: String
            do {
                respContent = try await session.respond(
                    to: AFMLanguage.modelInput(context, english: english, nextSentence: nextMode),
                    options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: maxTokens)).content
            } catch {
                // 高熵混串被護欄釘時的降級：純 ASCII 尾段重試一次（探針實證：
                // 全文「我yabomish type ix type」被擋,尾段「type ix type」放行）。
                // 真實場景是混打夾序號/代碼類高熵片段;新 session 避免被擋 turn 污染 transcript。
                let tail = Self.trailingASCIIRun(context)
                guard tail.count >= 3, tail.count < context.count else {
                    DebugLog.log("AFM completion skipped: \(error.localizedDescription)")
                    return
                }
                DebugLog.log("AFM retry: 以 ASCII 尾段 \(tail.count) 字重試(首發:\(error.localizedDescription))")
                let retrySession = LanguageModelSession(model: model, instructions: stylePrefix + baseInstr)
                respContent = try await retrySession.respond(
                    to: AFMLanguage.modelInput(tail, english: english, nextSentence: nextMode),
                    options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: maxTokens)).content
            }
            let text = respContent.trimmingCharacters(in: .whitespacesAndNewlines)
            DebugLog.log("AFM resp='\(text)' english=\(english)")
            guard gen == Self.generation, host.isActiveSession, host.engine.composing.isEmpty,
                  modeAllowed(host: host), host.engPrefix.isEmpty, !text.isEmpty else { return }
            let clean = Self.capAFMContinuation(text, english: english)
            if Self.isAFMMetaResponse(clean) { return }
            guard AFMLanguage.responseMatchesLanguage(clean, english: english) else {
                DebugLog.log("AFM skipped wrong language: '\(clean)' english=\(english)")
                return
            }
            // 多候選：afmCandidateCount 條（每次換 prompt 變體，去重併列；失敗不擋前面已得）
            var suggestions = [clean]
            let wantTotal = min(3, max(1, YabomishPrefs.afmCandidateCount))
            var variant = 2
            while suggestions.count < wantTotal, variant <= 3 {
                guard gen == Self.generation, host.isActiveSession, host.engine.composing.isEmpty,
                      modeAllowed(host: host), host.engPrefix.isEmpty else { return }  // 過期/已組字/已切 session：不燒模型、不寫快取
                let suffix: String
                if english {
                    suffix = variant == 2 ? "\n(another way of saying it)" : "\n(yet another phrasing, shorter)"
                } else {
                    suffix = variant == 2 ? "\n（換個說法）" : "\n（再換一種說法，簡短一點）"
                }
                if let respN = try? await session.respond(
                    to: AFMLanguage.modelInput(context + suffix, english: english, nextSentence: nextMode),
                    options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: maxTokens)) {
                    let cleanN = Self.capAFMContinuation(respN.content.trimmingCharacters(in: .whitespacesAndNewlines), english: english)
                    if !cleanN.isEmpty, !Self.isAFMMetaResponse(cleanN),
                       AFMLanguage.responseMatchesLanguage(cleanN, english: english),
                       !suggestions.contains(cleanN) { suggestions.append(cleanN) }
                }
                variant += 1
            }
            // 顯示前最後檢查：gen 未過期、仍是目前 session、英文模式未開啟、非安全輸入欄位。
            // 另加語境相等：生成期間若有「只記語境不重排程」的送字（同音/注音/snippets 傾倒等），
            // 舊語境產生的建議已與文件脫節，不得顯示（context 上限 64 字，與觸發時所見相同，故可直接相等比對）。
            guard gen == Self.generation, host.isActiveSession, host.engine.composing.isEmpty,
                  modeAllowed(host: host), host.engPrefix.isEmpty, !IsSecureEventInputEnabled(),
                  host.engine.afmContextText == context else { return }
            lastSuggestion = clean
            lastContext = context
            lastTime = Date()
            lastEnglish = english
            ghostVisible = true
            scheduleGhostDismiss(host: host)
            host.engineDidSuggest(suggestions)
        } catch {
            DebugLog.log("AFM completion skipped: \(error.localizedDescription)")
            return
        }
        #endif
    }

    /// Re-arm：組字退至空時重顯快取建議（不重呼模型）。由 engineDidDeleteBack 呼叫。
    func afmRearmIfNeeded(host: AFMCompletionHost) {
        // 語境門檻：快取建議產生時的語境（lastContext，64 字尾段）必須與引擎目前
        // AFM 語境精確相等——退格逐字刪語境尾巴時，刪回同值才重顯；送出新字改了
        // 語境、或快取來自舊語境，一律不重顯（舊文案的「無新 commit」近似並不成立）。
        // 另：僅目前 session、英文模式未開啟、非 Secure Event Input 才可重顯。
        guard YabomishPrefs.afmSuggest, host.isActiveSession,
              modeAllowed(host: host), host.engPrefix.isEmpty, !IsSecureEventInputEnabled(),
              host.engine.composing.isEmpty,
              !lastContext.isEmpty, host.engine.afmContextText == lastContext,
              lastEnglish == AFMLanguage.targetEnglish(inputModeEnglish: host.engine.isEnglishMode, context: lastContext),
              let cached = lastSuggestion, !cached.isEmpty,
              Date().timeIntervalSince(lastTime) < 30 else { return }
        ghostVisible = true
        scheduleGhostDismiss(host: host)
        host.engineDidSuggest([cached])
    }
}
