#if !MINIMAL
import Cocoa
import InputMethodKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// `,,FIX` 校對流程與 controller 之間的最小介面；coordinator 不強持 controller。
protocol AFMProofreadHost: AnyObject {
    var isActiveSession: Bool { get }
    func proofreadContext() -> String
    func proofreadDidStart()
    func proofreadDidSuggest(_ preview: AFMProofreadPreview)
    func proofreadDidFail(_ message: String)
}

/// AFM 校對的非同步呼叫與 generation 作廢（與 AFM 停頓補全分開，互不干擾）。
final class AFMProofreadCoordinator {
    static var generation = 0
    private(set) var isPending = false

    /// 作廢在途校對（activate／deactivate／新按鍵）；bumpGen=false 供過期 session 使用。
    func invalidate(bumpGen: Bool = true) {
        if bumpGen { Self.generation += 1 }
        isPending = false
    }

    func request(host: AFMProofreadHost) {
        guard YabomishPrefs.afmSuggest else {
            host.proofreadDidFail("AFM 未開啟（設定 → 聯想）")
            return
        }
        guard host.isActiveSession else { return }
        if IsSecureEventInputEnabled() {
            host.proofreadDidFail("密碼欄位中不校對")
            return
        }
        let raw = host.proofreadContext()
        let context = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !context.isEmpty else {
            host.proofreadDidFail("目前沒有可校對的文字")
            return
        }
        Self.generation += 1
        let gen = Self.generation
        isPending = true
        host.proofreadDidStart()
        Task { @MainActor in
            await self.complete(gen: gen, context: context, host: host)
        }
    }

    @MainActor
    private func complete(gen: Int, context: String, host: AFMProofreadHost) async {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            await complete26(gen: gen, context: context, host: host)
            return
        }
        #endif
        finishFailure(gen: gen, message: "AFM 校對需 macOS 26 以上", host: host)
    }

    @MainActor
    @available(macOS 26.0, *)
    private func complete26(gen: Int, context: String, host: AFMProofreadHost) async {
        #if canImport(FoundationModels)
        guard gen == Self.generation, host.isActiveSession, !IsSecureEventInputEnabled() else {
            if gen == Self.generation { isPending = false }
            return
        }
        let model = SystemLanguageModel.default
        guard model.availability == .available else {
            finishFailure(gen: gen, message: "AFM 目前不可用", host: host)
            return
        }
        do {
            let session = LanguageModelSession(model: model, instructions: AFMProofread.instruction)
            let response = try await session.respond(
                to: AFMProofread.prompt(context: context),
                options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 96)
            ).content
            guard gen == Self.generation, host.isActiveSession, !IsSecureEventInputEnabled(),
                  host.proofreadContext().trimmingCharacters(in: .whitespacesAndNewlines) == context else {
                if gen == Self.generation { isPending = false }
                return
            }
            isPending = false
            switch AFMProofread.validate(original: host.proofreadContext(), candidate: response) {
            case .unchanged:
                host.proofreadDidFail("沒有發現明顯錯字")
            case .corrected(let preview):
                host.proofreadDidSuggest(preview)
            case .rejected(let reason):
                DebugLog.log("AFM proofread rejected: \(reason) candidate='\(response.prefix(60))'")
                host.proofreadDidFail("無法安全校正（已保留原文）")
            }
        } catch {
            DebugLog.log("AFM proofread failed: \(error.localizedDescription)")
            finishFailure(gen: gen, message: "AFM 校對失敗（已保留原文）", host: host)
        }
        #endif
    }

    @MainActor
    private func finishFailure(gen: Int, message: String, host: AFMProofreadHost) {
        guard gen == Self.generation else { return }
        isPending = false
        guard host.isActiveSession else { return }
        host.proofreadDidFail(message)
    }
}
#endif
