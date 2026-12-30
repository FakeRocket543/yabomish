import SwiftUI

// nano 離線契約:整頁編譯期排除(MINIMAL binary 無 AI 設定面、無 Keychain 讀寫路徑)
#if !MINIMAL

/// AI 分頁：,,AI／,,PR（一鍵指令）的 AI 來源設定。
///
/// 一般使用者走「設定精靈」：自動偵測可用的 AI（macOS 內建 fm／本機
/// Ollama、LM Studio、oMLX／雲端服務商），選一個、填最少欄位、送一句實測。
/// 進階使用者按「跳過精靈」直接編編輯指令／API 欄位（cli/http 兩種模式）。
///
/// cli ：spawn aiCommand（預設 /usr/bin/fm respond，Apple Intelligence）。
/// http ：OpenAI Chat Completions 相容端點（服務商下拉由 models.dev
///        catalog 帶 base URL 與模型清單；自訂端點手填）。
///
/// preset 區塊直接編輯 commands.json 的 type:"preset" 條目——
/// key 本身就是指令（,,ig），name 是顯示名，prompt 支援 {clip}/{input}。
struct AITab: View {
    @Bindable var store: PrefsStore

    // MARK: 精靈狀態
    enum WizardStep { case detect, choose, configure, test }
    @State var wizardActive = false          // 已設定過的使用者點「重新執行」
    @State var wizardStep: WizardStep = .detect
    @State var probing = true
    @State var options: [AIOption] = []
    /// 偵測到的本機端點（一鍵指令每列的 AI 來源 picker 用）
    @State var detectedLocals: [(port: Int, title: String)] = []
    @State var chosen: AIOption?
    @State var localModel = ""
    /// 雲端步驟的本地緩衝——直接綁 store 的話「跳過精靈」也會半套寫進全域。
    @State var wizBaseURL = ""
    @State var wizModel = ""
    @State var wizAPIKey = ""
    @State var testing = false
    @State var testOutput = ""
    @State var testOK: Bool? = nil

    struct AIOption: Identifiable {
        enum Kind { case builtin, local, cloud }
        let id: String
        let kind: Kind
        let title: String
        let subtitle: String
        var baseURL: String = ""
        var models: [String] = []
        /// 偵測到服務要求 API key（例如 oMLX 若啟用驗證）。
        var requiresAuth: Bool = false
    }

    // MARK: 手動模式狀態（models.dev catalog）
    struct Provider: Identifiable {
        let id: String
        let name: String
        let api: String?
        let doc: String?
        let modelIDs: [String]
    }
    struct ProviderDTO: Decodable {
        let name: String
        let api: String?
        let doc: String?
        let models: [String: ModelMeta]?
        struct ModelMeta: Decodable { let name: String? }
    }
    @State var catalog: [Provider] = []
    @State var catalogError: String? = nil
    @State var providerID: String = "custom"

    // MARK: Preset 狀態
    @State var presetRows: [PresetRow] = []
    @State var presetDirty = false
    @State var presetStatus = ""
    struct PresetRow: Identifiable {
        var id = UUID()
        var key = ""
        var name = ""
        var prompt = ""
        /// ""=跟隨預設；builtin；local:<port>；cloud；ep:<名稱>（已存端點）；custom-keep（無法辨識的原 ai dict）
        var aiTarget = ""
        var aiRaw: [String: Any]? = nil
    }

    // MARK: 端點管理（ai-endpoints.json；preset 以名稱參照）
    @State var endpointRows: [EndpointRow] = []
    @State var endpointDirty = false
    @State var endpointStatus = ""
    struct EndpointRow: Identifiable {
        var id = UUID()
        var name = ""
        var baseURL = ""
        var model = ""
        /// 輸入框的值：存檔時寫進 Keychain（account endpoint/<名稱>），JSON 只存參照。
        var apiKey = ""
    }

    /// 內建範本（技能包）：「匯入預設範本」按 key 去重補齊，已存在的不覆寫。
    /// 清單本體在 AIConfigValidation.defaultPresets（可測試：數量、ig、key 合法）。
    let defaultPresets: [PresetRow] = AIConfigValidation.defaultPresets.map {
        PresetRow(key: $0.key, name: $0.name, prompt: $0.prompt)
    }

    private var wizardVisible: Bool { !store.aiSetupDone || wizardActive }

    var body: some View {
        SettingsPage {
            if wizardVisible {
                wizardIntro
                wizardStepSection
            } else {
                aiSourceSection
                if store.aiMode == "cli" { cliSection } else { httpSection }
                endpointSection
            }
            presetSection
            backupSection
        }
        .onAppear {
            loadPresets(); loadEndpoints(); fetchCatalog()
            if options.isEmpty && probing { detect() }
        }
    }


    // 設定包狀態（匯出／匯入邏輯在 AITab+Package.swift）
    @State var backupStatus = ""
}

/// runCLITest 的輸出緩衝。readability handler 與 termination handler 在不同執行緒寫入，以鎖保護。
/// 以 Data 累積、最後才解碼，避免多位元組 UTF-8 字元被切在兩個 chunk 之間時遺失。
final class OutputBuffer {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        defer { lock.unlock() }
        data.append(chunk)
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}
#endif
