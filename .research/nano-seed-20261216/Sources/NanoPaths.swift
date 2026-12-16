import Foundation

/// 資料目錄與字表路徑（固定——nano 身分唯一，不做變體推導）
enum NanoPaths {
    static let sharedDir = NSHomeDirectory() + "/Library/Application Support/YabomishNano"
    static let cinPath = sharedDir + "/liu.cin"
}
