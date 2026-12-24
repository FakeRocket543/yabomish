import Foundation

/// 英文候選窗定位解析(純函式,可測)。
/// 英文聯想面板與共用候選面板(AFM 續寫等 engine.isEnglishMode 路徑)
/// 共用同一答案,否則英文窗會在跟隨與固定之間跳位。
enum EnglishPanelPosition {
    /// - Parameters:
    ///   - mode: englishPanelMode pref 值:cursor/fixed/inherit(未知值視為 cursor)
    ///   - globalFixed: 中文全局 panelPosition 是否為 fixed(inherit 檔用)
    /// - Returns: 英文窗是否固定。cursor 預設跟隨游標--鏈式預測決策點在游標,
    ///   視線不應跳走;固定派 power user 可選 fixed 或 inherit 跟隨中文設定。
    static func fixed(mode: String, globalFixed: Bool) -> Bool {
        switch mode {
        case "fixed": return true
        case "inherit": return globalFixed
        default: return false
        }
    }
}
