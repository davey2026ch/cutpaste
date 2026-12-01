import Cocoa

/// 「替用户按键」的薄封装：统一带标记，键盘监听里能识别出是自己发的
enum AXKey {
    static func performCopy() { KeySync.chord(8) }
    static func performCut() { KeySync.chord(7) }
    static func performPaste() { KeySync.chord(9) }
    static func performSelectAll() { KeySync.chord(0) }
    static func performEnter() { KeySync.chord(36) }
}
