import Cocoa
import InputMethodKit

/// 字表匯入：首次啟用無字表時主動提示（每行程一次），
/// 輸入法選單「匯入字表⋯」隨時可再匯。全部在 IM 行程內完成，無外部程式。
enum ImportFlow {
    private static var prompted = false

    /// 首次啟用且無字表：說明後直接開檔案選擇器。使用者取消則本次不再煩，
    /// 下次啟用（或選單手動匯入）再說。
    static func offerImportIfNeeded() {
        guard !prompted else { return }
        prompted = true
        DispatchQueue.main.async {
            NSApp.setActivationPolicy(.accessory)
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "尚未偵測到字表"
            alert.informativeText = "Yabomish nano 需要嘸蝦米字表（liu.cin）才能輸入中文。\n請選擇你的 liu.cin 檔案；之後可隨時從輸入法選單「匯入字表⋯」更換。"
            alert.addButton(withTitle: "選擇字表⋯")
            alert.addButton(withTitle: "稍後")
            alert.alertStyle = .warning
            alert.window.level = .modalPanel
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            importCIN()
        }
    }

    /// 檔案選擇器 → 複製到資料目錄 → 重新載入。選單與首用提示共用。
    static func importCIN() {
        DispatchQueue.main.async {
            NSApp.setActivationPolicy(.accessory)
            NSApp.activate(ignoringOtherApps: true)
            let panel = NSOpenPanel()
            panel.prompt = "匯入"
            panel.message = "選擇嘸蝦米字表 (.cin)"
            panel.allowedContentTypes = [.plainText, .data]
            panel.allowsOtherFileTypes = true
            panel.canChooseDirectories = false
            panel.level = .floating
            guard panel.runModal() == .OK, let src = panel.url else { return }
            let fm = FileManager.default
            try? fm.createDirectory(atPath: NanoPaths.sharedDir, withIntermediateDirectories: true)
            let dst = NanoPaths.cinPath
            do {
                try fm.removeItem(atPath: dst)
                try fm.copyItem(at: src, to: URL(fileURLWithPath: dst))
                let n = NanoInputController.table.load(path: NanoPaths.cinPath)
                if n > 0 {
                    Toast.show("字表匯入成功（\(n) 組碼）", duration: 2.5)
                } else {
                    showError("檔案內沒有可用的字碼條目——請確認是嘸蝦米格式的 .cin")
                }
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    private static func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "匯入失敗"
        alert.informativeText = message
        alert.alertStyle = .critical
        alert.window.level = .modalPanel
        alert.runModal()
    }
}
