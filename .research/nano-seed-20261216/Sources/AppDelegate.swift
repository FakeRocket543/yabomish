import Cocoa
import InputMethodKit

// 無 nib 輸入法:delegate 只能靠 principal class init 接上(原版 NSManualApplication 模式)。
// 少了這層,NSApplicationMain 實體化後 delegate=nil,applicationDidFinishLaunching 永不執行,
// IMKServer 永不建立--進程活著但腦死,imklaunchagent 報 endpoint 不存在。
class NSManualApplication: NSApplication {
    private let appDelegate = AppDelegate()
    override init() {
        super.init()
        self.delegate = appDelegate
    }
    required init?(coder: NSCoder) { fatalError() }
}

@main
class AppDelegate: NSObject, NSApplicationDelegate {
    static var server: IMKServer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let name = Bundle.main.infoDictionary?["InputMethodConnectionName"] as? String
        Self.server = IMKServer(name: name, bundleIdentifier: Bundle.main.bundleIdentifier)
        let n = NanoInputController.table.load(path: NanoPaths.cinPath)
        NSLog("YabomishNano: loaded \(n) entries from \(NanoPaths.cinPath)")
    }
}
