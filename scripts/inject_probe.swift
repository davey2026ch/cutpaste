import Cocoa
import ApplicationServices

// 独立验证：往任意 App 的控件上注入一个原生右键菜单项，并确认它真的弹出来了
// 用法：inject_probe <目标App名>
// 流程：找到目标 App 里第一个支持 AXShowMenu 的元素 → 注入 → 模拟右键 → 读「谁在最前」

let me = getpid()

func attr(_ e: AXUIElement, _ k: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil
}
func str(_ e: AXUIElement, _ k: String) -> String { attr(e, k) as? String ?? "" }
func kids(_ e: AXUIElement) -> [AXUIElement] { attr(e, "AXChildren") as? [AXUIElement] ?? [] }
func actions(_ e: AXUIElement) -> [String] {
    var n: CFArray?
    _ = AXUIElementCopyActionNames(e, &n)
    return n as? [String] ?? []
}
func frame(_ e: AXUIElement) -> CGRect? {
    guard let pv = attr(e, "AXPosition"), let sv = attr(e, "AXSize") else { return nil }
    var p = CGPoint.zero, s = CGSize.zero
    guard AXValueGetValue(pv as! AXValue, .cgPoint, &p), AXValueGetValue(sv as! AXValue, .cgSize, &s) else { return nil }
    return CGRect(origin: p, size: s)
}

// 1. 找一个可注入的元素
let targetName = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Finder"
guard let target = NSWorkspace.shared.runningApplications.first(where: {
    ($0.localizedName ?? "") == targetName || ($0.bundleIdentifier ?? "") == targetName
}) else { print("找不到", targetName); exit(1) }
let appEl = AXUIElementCreateApplication(target.processIdentifier)

var candidate: AXUIElement?
var candidateInfo = ""
func walk(_ e: AXUIElement, _ depth: Int) {
    guard depth <= 8, candidate == nil else { return }
    if actions(e).contains("AXShowMenu"), let f = frame(e), f.width > 8, f.height > 8 {
        candidate = e
        candidateInfo = "\(str(e, "AXRole")) title=\(str(e, "AXTitle")) desc=\(str(e, "AXDescription")) frame=\(f)"
        return
    }
    for k in kids(e) { walk(k, depth + 1) }
}
let t0 = Date()
walk(appEl, 0)
print("遍历耗时 \(String(format: "%.1f", Date().timeIntervalSince(t0) * 1000)) ms")
guard let element = candidate, let ef = frame(element) else { print("没找到可注入元素"); exit(2) }
print("候选元素:", candidateInfo)

// 2. 造按钮并注入
let size = CGSize(width: 40, height: 20)
let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
window.isOpaque = false
window.backgroundColor = .clear
window.alphaValue = 0.01
window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)))
window.collectionBehavior = [.canJoinAllSpaces, .stationary]
let button = NSButton(frame: NSRect(origin: .zero, size: size))
button.title = ""
button.isBordered = false
button.bezelStyle = .regularSquare
window.contentView?.addSubview(button)

func elementOfView(_ view: NSView) -> AXUIElement? {
    let app = AXUIElementCreateApplication(me)
    func find(_ e: AXUIElement, _ d: Int) -> AXUIElement? {
        guard d < 10 else { return nil }
        for k in kids(e) {
            if str(k, "AXRole") == "AXButton" { return k }
            if let f = find(k, d + 1) { return f }
        }
        return nil
    }
    return find(app, 0)
}
guard let buttonEl = elementOfView(button) else { print("拿不到按钮 AX 元素"); exit(3) }
print("按钮 AX 元素: role=\(str(buttonEl, "AXRole"))")

guard let parent = attr(element, "AXParent") as! AXUIElement?,
      let siblings = attr(parent, "AXChildren") as? [AXUIElement],
      let index = siblings.firstIndex(where: { CFEqual($0, element) }) else {
    print("拿不到父节点或索引"); exit(4)
}
print("父节点 children 共 \(siblings.count) 个，元素索引 \(index)")

var rawGroup: AXUIElement?
AXGroupCreate(&rawGroup)
guard let group = rawGroup else { print("AXGroupCreate 失败"); exit(5) }
print("AXGroupCreate 成功")

guard let list = CFArrayCreateMutable(nil, 2, nil) else { exit(6) }
CFArrayAppendValue(list, element)
CFArrayAppendValue(list, buttonEl)
let s1 = AXUIElementSetAttributeValue(group, "AXChildren" as CFString, list)
print("设置 group children:", s1.rawValue)

guard let inserted = CFArrayCreateMutable(nil, 1, nil) else { exit(6) }
CFArrayAppendValue(inserted, group)
let s2 = AXUIElementSetAttributeValue(parent, "AXChildren" as CFString, inserted)
print("替换 parent children:", s2.rawValue, s2 == .success ? "✅ 注入完成" : "❌ 注入失败")

// 3. 把临时窗口摆到元素位置（AXPress 需要真实窗口，否则会打开主屏上的窗口）
let screenH = NSScreen.screens.first?.frame.height ?? 1080
let rect = NSRect(x: ef.midX, y: screenH - ef.maxY, width: size.width, height: size.height)
window.setFrame(rect, display: true)
window.orderFrontRegardless()

// 4. 模拟右键
let clickPoint = CGPoint(x: ef.midX, y: ef.midY)
print("将在 (\(Int(clickPoint.x)), \(Int(clickPoint.y))) 右键")
target.activate()
usleep(200_000)
let src = CGEventSource(stateID: .hidSystemState)
for t in [CGEventType.rightMouseDown, .rightMouseUp] {
    CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: clickPoint, mouseButton: .right)?.post(tap: .cghidEventTap)
    usleep(30_000)
}
usleep(600_000)

// 5. 看前台是谁
let front = NSWorkspace.shared.frontmostApplication
print("右键后前台:", front?.localizedName ?? "nil", front?.bundleIdentifier ?? "")
print(front?.processIdentifier == me ? "✅ 我们的进程拿到了菜单（注入生效）" : "❌ 菜单没弹出来")

// 6. 再检查：屏幕上是否出现了我们进程的菜单窗口
if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] {
    let mine = list.filter { ($0[kCGWindowOwnerPID as String] as? Int) == Int(me) }
    print("我们进程在屏上的窗口数:", mine.count)
    for w in mine { print("   layer=\(w[kCGWindowLayer as String] ?? "") bounds=\(w[kCGWindowBounds as String] ?? "")") }
}

// 留时间看结果
RunLoop.current.run(until: Date().addingTimeInterval(1.0))
exit(0)
