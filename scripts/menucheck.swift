// 菜单检查工具：右键指定文件/文件夹，把菜单里的所有项目打印出来
// 用法：menucheck <要右键的文件或文件夹名>
// 目的：确认「剪切」到底在不在菜单里（在哪个位置）

import Cocoa
import ApplicationServices

setvbuf(stdout, nil, _IONBF, 0)

func attr(_ e: AXUIElement, _ k: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil
}
func kids(_ e: AXUIElement) -> [AXUIElement] { attr(e, "AXChildren") as? [AXUIElement] ?? [] }
func role(_ e: AXUIElement) -> String { attr(e, "AXRole") as? String ?? "?" }
func label(_ e: AXUIElement) -> String {
    for k in ["AXTitle", "AXDescription", "AXValue"] {
        if let s = attr(e, k) as? String, !s.isEmpty { return s }
    }
    return ""
}
func frame(_ e: AXUIElement) -> CGRect? {
    guard let pv = attr(e, "AXPosition"), let sv = attr(e, "AXSize") else { return nil }
    var p = CGPoint.zero, s = CGSize.zero
    guard AXValueGetValue(pv as! AXValue, .cgPoint, &p),
          AXValueGetValue(sv as! AXValue, .cgSize, &s) else { return nil }
    return CGRect(origin: p, size: s)
}

let target = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "测试目录"

guard let finder = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.finder" }) else {
    print("访达没运行"); exit(1)
}
let ax = AXUIElementCreateApplication(finder.processIdentifier)
guard let windows = attr(ax, "AXWindows") as? [AXUIElement],
      let window = windows.first(where: { $0 as AnyObject !== NSNull() }) else {
    print("没有访达窗口"); exit(2)
}

// 找目标图标
var icon: AXUIElement?
func findIcon(_ e: AXUIElement, _ d: Int) {
    guard d < 14, icon == nil else { return }
    if role(e) == "AXImage", label(e).contains(target) { icon = e; return }
    for k in kids(e) { findIcon(k, d + 1) }
}
findIcon(window, 0)
guard let ic = icon, let fr = frame(ic) else {
    print("窗口里找不到「\(target)」"); exit(3)
}
print("找到：\(label(ic))  位置 \(Int(fr.minX)),\(Int(fr.minY))")

finder.activate()
usleep(800_000)

// 右键
let src = CGEventSource(stateID: .hidSystemState)
let pt = CGPoint(x: fr.midX, y: fr.midY)
CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: pt, mouseButton: .right)?.post(tap: .cghidEventTap)
usleep(150_000)
CGEvent(mouseEventSource: src, mouseType: .rightMouseDown, mouseCursorPosition: pt, mouseButton: .right)?.post(tap: .cghidEventTap)
usleep(100_000)
CGEvent(mouseEventSource: src, mouseType: .rightMouseUp, mouseCursorPosition: pt, mouseButton: .right)?.post(tap: .cghidEventTap)
usleep(2_000_000)

// 读菜单（从访达进程 + 系统级两处找）
print("\n=== 菜单项 ===")
var items: [String] = []
func walk(_ e: AXUIElement, _ d: Int) {
    guard d < 3 else { return }
    if role(e) == "AXMenuItem" {
        let l = label(e)
        if !l.isEmpty {
            let hasSub = kids(e).contains { role($0) == "AXMenu" }
            items.append(String(repeating: "  ", count: d) + l + (hasSub ? " ▸" : ""))
        }
    }
    for k in kids(e) { walk(k, d + 1) }
}
for w in windows { walk(w, 0) }
walk(AXUIElementCreateSystemWide(), 0)

if items.isEmpty {
    print("(读不到菜单项 —— 可能需要辅助功能权限，或菜单已关闭)")
} else {
    for i in items { print(i) }
}

let hasCut = items.contains { $0.contains("剪切") }
print("\n结论：菜单里\(hasCut ? "有" : "没有")「剪切」")

// 关掉菜单
CGEvent(keyboardEventSource: src, virtualKey: 53, keyDown: true)?.post(tap: .cghidEventTap)
