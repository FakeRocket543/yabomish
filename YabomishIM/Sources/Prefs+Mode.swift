import Foundation
import Cocoa

// 模式指示器、輸入模式策略與其他模式／顯示偏好。
extension YabomishPrefs {
    /// 繁體送出前轉簡體（variant-matrix output-conversion；預設關）
    static var outputSimplified: Bool {
        get { snapshotValue(\.outputSimplified) }
        set {
            defaults.set(newValue, forKey: "outputSimplified")
            refreshSnapshot()
        }
    }

    /// 同音字查詢包含多音字的罕見讀音（如「色」的 ㄕㄜˋ）
    static var homophoneMultiReading: Bool {
        get { snapshotValue(\.homophoneMultiReading) }
        set {
            defaults.set(newValue, forKey: "homophoneMultiReading")
            refreshSnapshot()
        }
    }

    /// 同音字模式：選字送出後自動退出（預設關閉，維持既有行為）
    static var homophoneAutoExit: Bool {
        get { snapshotValue(\.homophoneAutoExit) }
        set {
            defaults.set(newValue, forKey: "homophoneAutoExit")
            refreshSnapshot()
        }
    }

    /// 可選的常駐中英模式指示器："off"（預設）／"menubar"（獨立選單列指示器）／
    /// "floating"（右下可拖曳狀態窗）／"both"（兩者同時顯示，複選）。
    /// 只顯示 Yabomish 內部模式，不改系統 menu bar 的 Input Source 圖示；不影響 showActivateToast 的中央 HUD。
    static var modeIndicatorStyle: String {
        get { snapshotValue(\.modeIndicatorStyle) }
        set {
            defaults.set(ModeIndicatorPolicy.normalizedStyle(newValue), forKey: "modeIndicatorStyle")
            refreshSnapshot()
        }
    }

    /// 右下狀態窗圖示大小（10...24 pt）；只影響常駐右下狀態窗的炸蝦標。
    static var modeIndicatorFontSize: CGFloat {
        get { snapshotValue(\.modeIndicatorFontSize) }
        set {
            defaults.set(Double(ModeIndicatorPolicy.normalizedFloatingFontSize(newValue)),
                         forKey: "modeIndicatorFontSize")
            refreshSnapshot()
        }
    }

    /// 右下狀態窗背景透明度（0.3...1.0）；只套底色，文字保持不透明。
    static var modeIndicatorBgOpacity: CGFloat {
        get { snapshotValue(\.modeIndicatorBgOpacity) }
        set {
            defaults.set(Double(ModeIndicatorPolicy.normalizedFloatingBgOpacity(newValue)),
                         forKey: "modeIndicatorBgOpacity")
            refreshSnapshot()
        }
    }

    private static let modeIndicatorXKey = "modeIndicatorX"
    private static let modeIndicatorYKey = "modeIndicatorY"

    /// 右下狀態窗最後儲存的螢幕座標（nil = 尚未拖曳過，使用右下角預設位置）。
    static var modeIndicatorOrigin: NSPoint? {
        get {
            guard defaults.object(forKey: modeIndicatorXKey) != nil,
                  defaults.object(forKey: modeIndicatorYKey) != nil else { return nil }
            return NSPoint(x: defaults.double(forKey: modeIndicatorXKey),
                           y: defaults.double(forKey: modeIndicatorYKey))
        }
        set {
            if let p = newValue {
                defaults.set(Double(p.x), forKey: modeIndicatorXKey)
                defaults.set(Double(p.y), forKey: modeIndicatorYKey)
            } else {
                defaults.removeObject(forKey: modeIndicatorXKey)
                defaults.removeObject(forKey: modeIndicatorYKey)
            }
        }
    }

    /// 輸入模式策略：remember(預設)／resetChinese／resetEnglish。
    static var inputModePolicy: String {
        get { snapshotValue(\.inputModePolicy) }
        set {
            defaults.set(newValue, forKey: "inputModePolicy")
            refreshSnapshot()
        }
    }

    /// 密碼／安全欄位放行：macOS Secure Event Input 啟用時，預設（false）
    /// IM 直接放行按鍵不處理——組字緩衝、字頻學習、debug.log 都不接觸密碼。
    /// 設 true 則安全欄位照常組字；即使如此，安全期間 debug.log 與字頻
    /// 學習依然靜音（不落檔），僅在記憶體中處理。
    static var allowSecureInput: Bool {
        get { snapshotValue(\.allowSecureInput) }
        set {
            defaults.set(newValue, forKey: "allowSecureInput")
            refreshSnapshot()
        }
    }

    /// 標點配對：打「自動補」（iOS 風格）。關閉則各別輸出（macOS 傳統）。
    static var punctuationPairing: Bool {
        get { snapshotValue(\.punctuationPairing) }
        set {
            defaults.set(newValue, forKey: "punctuationPairing")
            refreshSnapshot()
        }
    }

    /// Debug mode: write detailed logs to AppConstants.sharedDir/debug.log
    static var debugMode: Bool {
        get { snapshotValue(\.debugMode) }
        set {
            defaults.set(newValue, forKey: "debugMode")
            refreshSnapshot()
        }
    }

    /// 候選字高對比模式：加粗 + 文字陰影
    static var highContrast: Bool {
        get { snapshotValue(\.highContrast) }
        set {
            defaults.set(newValue, forKey: "highContrast")
            refreshSnapshot()
        }
    }

    /// 同步資料夾（nil = 不開啟，使用本機 AppConstants.sharedDir）— 同步 freq.json + tables/*.txt
    static var syncFolder: String? {
        get { snapshotValue(\.syncFolder) }
        set {
            defaults.set(newValue, forKey: "syncFolder")
            refreshSnapshot()
        }
    }
}
