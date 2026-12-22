import Foundation
import CoreGraphics

/// 固定窗碰撞迴避——純幾何決策（無 AppKit 依賴,可單元測試）。
///
/// 觸發採 2D 交集（水平也要相交）：垂直帶相交只說明游標在底部,
/// 窗是內容寬的緊湊橫條——置中窗 vs 左緣打字的游標,垂直相交但
/// 根本沒蓋到字,水平也算進來才是「真的碰撞」的嚴格判定。
/// 水平 8px 微膨脹是提前量：插入點是文字右緣,再打一碼就鑽進窗底,
/// 提前一字寬觸發免去「先遮一下才抬」的閃爍。
/// 測試對象恆為「家位」而非迴避後位置——家位不動,判定穩定無振盪。
enum FixedAvoidance {
    /// - Returns: 應採用的窗框原點;`nil` 表示改走游標定位（followCursor 碰撞時）;
    ///   無碰撞或 mode=="off" 時回傳 home 原樣。
    static func resolve(home: NSPoint, frameSize: NSSize, caret: NSRect,
                        mode: String, gap: CGFloat, visibleFrame: NSRect) -> NSPoint? {
        guard mode != "off" else { return home }
        let homeRect = NSRect(origin: home, size: frameSize)
        let band = caret.insetBy(dx: -8, dy: -2)
        guard homeRect.intersects(band) else { return home }
        if mode == "followCursor" { return nil }
        // raise: 窗底抬到輸入行頂 + gap（y 向上為正）,頂端溢出 clamp
        var newY = caret.maxY + gap
        let topLimit = visibleFrame.maxY - frameSize.height
        if newY > topLimit { newY = topLimit }
        return NSPoint(x: home.x, y: newY)
    }
}
