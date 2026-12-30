import Cocoa
import InputMethodKit

// 按鍵路由的 controller adapter：實際路由在 InputKeyRouter。
extension YabomishInputController: InputKeyRoutingHost {}
