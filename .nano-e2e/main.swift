import Cocoa

// NanoE2E v2 — 無人值守 live 測試受測體。
// 設計(師承 tools/e2e_live):全依賴日誌,不依賴 focus 查詢——
// ACTIVE 日誌由系統回呼保證,有 ACTIVE 才代表真能收鍵。
let logPath = "/tmp/nano-e2e-events.log"
FileManager.default.createFile(atPath: logPath, contents: nil)
func elog(_ s: String) {
    let line = String(format: "%.3f|%@", ProcessInfo.processInfo.systemUptime, s)
    if let h = FileHandle(forWritingAtPath: logPath) {
        h.seekToEndOfFile(); h.write((line + "\n").data(using: .utf8)!); h.closeFile()
    }
}

final class SpyTextView: NSTextView {
    override func insertText(_ string: Any, replacementRange: NSRange) {
        let s = (string as? String) ?? (string as? NSAttributedString)?.string ?? "?"
        elog("INSERT|\(s.debugDescription)")
        super.insertText(string, replacementRange: replacementRange)
    }
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        let s = (string as? String) ?? (string as? NSAttributedString)?.string ?? "?"
        elog("MARKED|\(s.debugDescription)")
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    }
    override func unmarkText() { elog("UNMARK|"); super.unmarkText() }
}

final class App: NSObject, NSApplicationDelegate {
    var win: NSWindow!
    var tv: SpyTextView!
    func applicationDidFinishLaunching(_ n: Notification) {
        win = NSWindow(contentRect: NSRect(x: 240, y: 240, width: 520, height: 280),
                       styleMask: [.titled], backing: .buffered, defer: false)
        win.title = "NanoE2E"
        win.level = .floating
        let scroll = NSScrollView(frame: NSRect(x: 10, y: 10, width: 500, height: 240))
        tv = SpyTextView(frame: scroll.bounds)
        tv.font = .systemFont(ofSize: 24)
        scroll.documentView = tv
        win.contentView!.addSubview(scroll)
        win.makeKeyAndOrderFront(nil)
        win.makeFirstResponder(tv)
        NSApp.activate(ignoringOtherApps: true)
        elog("READY|")
    }
    func applicationDidBecomeActive(_ n: Notification) {
        win.makeFirstResponder(tv)
        let key = win.isKeyWindow
        let resp = win.firstResponder === tv
        elog("ACTIVE key=\(key) resp=\(resp)")
    }
    func applicationDidResignActive(_ n: Notification) { elog("RESIGN|") }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let d = App()
app.delegate = d
app.run()
