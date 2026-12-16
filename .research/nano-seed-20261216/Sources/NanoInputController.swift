import Cocoa
import InputMethodKit

/// 極簡嘸蝦米輸入法 controller。設計原則：任何按鍵行為都可預測——
/// space 只在有候選時送字，無候選嗶聲（絕不靜默吞組字）；
/// 無英文模式——按住 Shift 的按鍵一律放行給系統（暫時英文）；
/// 數字鍵只在組字中攔截選字，組字空時照常送數字。
class NanoInputController: IMKInputController {

    static let table = CinTable()

    private var composing = ""
    private var candidates: [String] = []
    private var client_: (NSObjectProtocol & IMKTextInput)?

    /// 簡體輸出模式（持久於本 bundle 的 defaults suite）
    private var outputSimplified: Bool {
        get { UserDefaults(suiteName: Bundle.main.bundleIdentifier ?? "")?.bool(forKey: "outputSimplified") ?? false }
        set { UserDefaults(suiteName: Bundle.main.bundleIdentifier ?? "")?.set(newValue, forKey: "outputSimplified") }
    }

    /// 自動送字(唯一候選且不可加長時免按空白)。預設關:開著會與嘸蝦米
    /// 空白鍵節奏衝突——送字後反射性補按的 space 穿透成字面空格,
    /// 最常見於標點前。關閉時每個 commit 都由空白鍵明示,永無雜散空格。
    /// 鍵名與 stable 對齊,統一核心共用。
    private var autoCommit: Bool {
        get { UserDefaults(suiteName: Bundle.main.bundleIdentifier ?? "")?.bool(forKey: "autoCommit") ?? false }
        set { UserDefaults(suiteName: Bundle.main.bundleIdentifier ?? "")?.set(newValue, forKey: "autoCommit") }
    }

    // MARK: - keycode → 字元（overrideKeyboard 鎖定 ABC 佈局）

    private static let keyCodeToChar: [UInt16: Character] = [
        0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v",
        11: "b", 12: "q", 13: "w", 14: "e", 15: "r", 16: "y", 17: "t",
        31: "o", 32: "u", 34: "i", 35: "p", 37: "l", 38: "j", 40: "k",
        45: "n", 46: "m",
        43: ",", 47: ".", 39: "'", 33: "[", 30: "]", 41: ";", 44: "/",
    ]
    private static let keyCodeToDigit: [UInt16: Character] = [
        18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0",
    ]

    // MARK: - IMK 生命週期

    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        if let client = sender as? (NSObjectProtocol & IMKTextInput) {
            client.overrideKeyboard(withKeyboardNamed: "com.apple.keylayout.ABC")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak client] in
                client?.overrideKeyboard(withKeyboardNamed: "com.apple.keylayout.ABC")
            }
        }
        if Self.table.isEmpty { ImportFlow.offerImportIfNeeded() }
    }

    override func deactivateServer(_ sender: Any!) {
        dropComposition()
        super.deactivateServer(sender)
    }

    override func recognizedEvents(_ sender: Any!) -> Int {
        Int(NSEvent.EventTypeMask.keyDown.rawValue)
    }

    override func menu() -> NSMenu! {
        let menu = NSMenu()
        let importItem = NSMenuItem(title: "匯入字表⋯", action: #selector(importTable), keyEquivalent: "")
        importItem.target = self
        menu.addItem(importItem)
        menu.addItem(.separator())
        let convItem = NSMenuItem(title: "輸出簡體中文", action: #selector(toggleSimplified), keyEquivalent: "")
        convItem.target = self
        convItem.state = outputSimplified ? .on : .off
        menu.addItem(convItem)
        menu.addItem(.separator())

        // 選字框位置：追隨游標 ⇄ 固定視窗（固定時可拖、記位）
        let posItem = NSMenuItem(title: PanelPrefs.followsCursor ? "選字框：追隨游標" : "選字框：固定視窗",
                                 action: #selector(togglePanelPosition), keyEquivalent: "")
        posItem.target = self
        menu.addItem(posItem)

        // 字級三檔（單選）
        let sizeMenu = NSMenu()
        let scales = [(0, "小"), (1, "中"), (2, "大")]
        for (v, label) in scales {
            let it = NSMenuItem(title: label, action: #selector(setFontScale(_:)), keyEquivalent: "")
            it.target = self
            it.tag = v
            it.state = PanelPrefs.fontScale == v ? .on : .off
            sizeMenu.addItem(it)
        }
        let sizeItem = NSMenuItem(title: "選字框字級", action: nil, keyEquivalent: "")
        sizeItem.submenu = sizeMenu
        menu.addItem(sizeItem)
        menu.addItem(.separator())
        let acItem = NSMenuItem(title: "自動送字", action: #selector(toggleAutoCommit), keyEquivalent: "")
        acItem.target = self
        acItem.state = autoCommit ? .on : .off
        menu.addItem(acItem)
        return menu
    }

    @objc private func toggleAutoCommit() {
        autoCommit.toggle()
        Toast.show(autoCommit ? "自動送字:開" : "自動送字:關")
    }

    @objc private func togglePanelPosition() {
        PanelPrefs.followsCursor.toggle()
        Toast.show(PanelPrefs.followsCursor ? "選字框：追隨游標" : "選字框：固定視窗（可拖曳）")
    }

    @objc private func setFontScale(_ sender: NSMenuItem) {
        PanelPrefs.fontScale = sender.tag
    }

    @objc private func importTable() { ImportFlow.importCIN() }

    @objc private func toggleSimplified() {
        outputSimplified.toggle()
        Toast.show(outputSimplified ? "輸出：簡體" : "輸出：繁體")
    }

    // MARK: - 按鍵分派

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let event, event.type == .keyDown,
              let client = sender as? (NSObjectProtocol & IMKTextInput) else { return false }
        client_ = client

        // 密碼欄位（Secure Event Input）：完全不碰——不組字、不攔鍵、不留痕
        if IsSecureEventInputEnabled() {
            if !composing.isEmpty { dropComposition() }
            return false
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) || flags.contains(.control) || flags.contains(.option) { return false }

        // Shift 按住：暫時英文——有組字先收尾（有候選送第一候選，無候選丟棄），按鍵放行給系統
        if flags.contains(.shift) {
            if !composing.isEmpty {
                if !candidates.isEmpty { commit(candidates[0], client: client) } else { dropComposition() }
            }
            return false
        }

        let keyCode = event.keyCode

        // 字表輸入鍵（字母與 ,.'[] 等）
        if let ch = Self.keyCodeToChar[keyCode], Self.table.isInputKey(ch) {
            appendInput(ch, client: client)
            return true
        }

        // 選字鍵（數字）：組字中且有候選才攔截，否則放行送數字
        if let digit = Self.keyCodeToDigit[keyCode] {
            guard !composing.isEmpty else { return false }
            if let idx = Self.table.selKeys.firstIndex(of: digit), idx < candidates.count {
                commit(candidates[idx], client: client)
            } else {
                NSSound.beep()
            }
            return true
        }

        switch keyCode {
        case 49: // Space
            guard !composing.isEmpty else { return false }
            if !candidates.isEmpty {
                commit(candidates[0], client: client)
            } else {
                // 無候選：嗶聲提示、保留組字——絕不靜默吞掉（issue #28 的根因之一）
                NSSound.beep()
            }
            return true
        case 36: // Enter：有候選送第一候選，無候選丟棄組字；空組字放行換行
            guard !composing.isEmpty else { return false }
            if !candidates.isEmpty { commit(candidates[0], client: client) } else { dropComposition() }
            return true
        case 53: // Escape：丟棄組字；空組字放行
            guard !composing.isEmpty else { return false }
            dropComposition()
            return true
        case 51: // Backspace：刪最後一碼；空組字放行刪文
            guard !composing.isEmpty else { return false }
            composing.removeLast()
            if composing.isEmpty { dropComposition() } else { refreshCandidates(client: client) }
            updateMarked(client: client)
            return true
        default:
            // 方向鍵／Tab／功能鍵：有組字先收尾再放行
            if !composing.isEmpty {
                if !candidates.isEmpty { commit(candidates[0], client: client) } else { dropComposition() }
            }
            return false
        }
    }

    // MARK: - 組字與送字

    private func appendInput(_ ch: Character, client: NSObjectProtocol & IMKTextInput) {
        var newComposing = composing + String(ch)
        if newComposing.count > Self.table.maxCodeLength {
            // 溢出：有候選先送第一候選、以本鍵起新組字；無候選嗶聲並以本鍵重頭開始
            if !candidates.isEmpty {
                commit(candidates[0], client: client)
            } else {
                NSSound.beep()
                clearState()
            }
            newComposing = String(ch)
        }
        composing = newComposing
        refreshCandidates(client: client)
        // 自動送字：唯一候選且不可加長（嘸蝦米核心節奏）
        if autoCommit, candidates.count == 1, composing.count >= 2, !Self.table.canExtend(composing) {
            commit(candidates[0], client: client)
            return
        }
        updateMarked(client: client)
    }

    private func refreshCandidates(client: NSObjectProtocol & IMKTextInput) {
        candidates = Self.table.lookup(composing)
        if candidates.isEmpty {
            CandidatePanel.shared.hide()
        } else {
            CandidatePanel.shared.show(candidates: candidates, selKeys: Self.table.selKeys,
                                       composing: composing, at: cursorPoint(client: client))
        }
    }

    private func commit(_ text: String, client: NSObjectProtocol & IMKTextInput) {
        let out = outputSimplified ? Convert.toSimplified(text) : text
        client.insertText(out, replacementRange: NSRange(location: NSNotFound, length: 0))
        clearState()
        clearMarked(client: client)
        // 查碼提示：單字送字後短暫顯示拆碼
        if text.count == 1, let hint = Self.table.codeHint(for: text) {
            Toast.show(hint, duration: 1.5)
        }
    }

    private func dropComposition() {
        clearState()
        if let client = client_ { clearMarked(client: client) }
    }

    private func clearState() {
        composing = ""
        candidates = []
        CandidatePanel.shared.hide()
    }

    private func updateMarked(client: NSObjectProtocol & IMKTextInput) {
        if composing.isEmpty { clearMarked(client: client); return }
        client.setMarkedText(composing,
                             selectionRange: NSRange(location: composing.count, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func clearMarked(client: NSObjectProtocol & IMKTextInput) {
        client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func cursorPoint(client: NSObjectProtocol & IMKTextInput) -> NSPoint? {
        var rect = client.firstRect(forCharacterRange: NSRange(location: 0, length: 0), actualRange: nil)
        if rect.origin.x == 0 && rect.origin.y == 0 {
            let sel = client.selectedRange()
            if sel.location != NSNotFound {
                rect = client.firstRect(forCharacterRange: NSRange(location: sel.location, length: 0), actualRange: nil)
            }
        }
        guard rect.origin.x != 0 || rect.origin.y != 0 else { return nil }
        // 候選列放游標下方一點
        return NSPoint(x: rect.origin.x, y: rect.origin.y - rect.height - 4)
    }
}
