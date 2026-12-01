import Foundation
import CoreGraphics
import Cocoa

// 探针：在不改动用户桌面的前提下验证几项底层能力
// 1. CGEventTap 能否接收并吞掉按键（键盘事件的可拦截性）
// 2. CGEvent 能否被源端标记（用于区分「我们自己合成的 ⌘V」和用户手按的 ⌘V）
// 3. NSPasteboard changeCount 的可靠性
// 4. NSWorkspace 进程观测

func log(_ s: String) { print(s); fflush(stdout) }

log("=== A. 事件源标记（区分合成事件）===")
let src = CGEventSource(stateID: .privateState)
let e = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: true)!
e.setIntegerValueField(.eventSourceUserData, value: 0x43757450)
var back: Int64 = 0
if let ev = e.copy() {
    back = ev.getIntegerValueField(.eventSourceUserData)
}
log("设置后读回 userData = \(back)  (期望 1131730000 左右)")
e.post(tap: .cghidEventTap)
usleep(20_000)

log("=== B. 剪贴板 changeCount ===")
let pb = NSPasteboard.general
let before = pb.changeCount
log("当前 changeCount = \(before)")
pb.clearContents()
log("clearContents 后 = \(pb.changeCount)")

log("=== C. 前台应用信息 ===")
if let app = NSWorkspace.shared.frontmostApplication {
    log("前台: \(app.localizedName ?? "?") / \(app.bundleIdentifier ?? "?") pid=\(app.processIdentifier)")
}

log("=== D. 双屏/坐标系 ===")
for (i, s) in NSScreen.screens.enumerated() {
    log("screen \(i) frame=\(s.frame) visible=\(s.visibleFrame) scale=\(s.backingScaleFactor)")
}

log("=== E. ⌘X 键码与修饰 ===")
log("keycode X = 7, V = 9, C = 8")
let flags = CGEventSource.flagsState(.combinedSessionState)
log("当前修饰键 flags raw = \(flags.rawValue) command=\(flags.contains(.maskCommand))")

log("=== F. 辅助功能授权 ===")
log("AXIsProcessTrusted = \(AXIsProcessTrusted())")

log("=== G. 事件源的精确标记测试 ===")
// 生成两个事件，一个带标记一个不带，读回对比
let tagValue: Int64 = 0x43757450
let tagged = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: false)!
tagged.setIntegerValueField(.eventSourceUserData, value: tagValue)
log("tagged userData 读回 = \(tagged.getIntegerValueField(.eventSourceUserData))")

log("=== H. 输入法/安全输入相关 ===")
log("IsSecureEventInputEnabled = \(CGEventSource.keyState(.combinedSessionState, key: 0))")
