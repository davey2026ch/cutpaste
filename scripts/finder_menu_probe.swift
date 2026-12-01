import Cocoa
import ApplicationServices

// 访达右键菜单注入原型
// 用法：finder_menu_probe [--keep]   （--keep 表示不自动移除，停留 8 秒）
// 验证点：
//   1. 能否用 AXChildren 交换把「文件行」与「临时按钮」组成一个可右键的组
//   2. 右键后是否出现我们自己的菜单项
//   3. 移除后访达是否恢复正常（不会让右键菜单少东西）

setvbuf(stdout, nil, _IONBF, 0)

func p(_ s: String) { print(s) }

guard let finder = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.finder" }) else {
    p("访达没在跑"); exit(1)
}
p("Finder pid=\(finder.processIdentifier) trusted=\(AXIsProcessTrusted())")
let axApp = AXUIElementCreateApplication(finder.processIdentifier)

func attr(_ e: AXUIElement, _ k: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil
}
func role(_ e: AXUIElement) -> String { attr(e, "AXRole") as? String ?? "" }
func kids(_ e: AXUIElement) -> [AXUIElement] { attr(e, "AXChildren") as? [AXUIElement] ?? [] }
func acts(_ e: AXUIElement) -> [String] {
    var n: CFArray?; _ = AXUIElementCopyActionNames(e, &n); return n as? [String] ?? []
}

// 找访达主窗口
guard let windows = attr(axApp, "AXWindows") as? [AXUIElement], let win = windows.first else {
    p("没有访达窗口"); exit(2)
}
p("窗口: \(attr(win, "AXTitle") as? String ?? "?") document=\(attr(win, "AXDocument") as? String ?? "?")")

// 找文件列表（AXOutline / AXTable / AXBrowser）
var listElement: AXUIElement?
var selCount = 0
func findList(_ e: AXUIElement, _ d: Int) {
    guard d < 8, listElement == nil else { return }
    let r = role(e)
    if r == "AXOutline" || r == "AXTable" || r == "AXBrowser" || r == "AXList" {
        let sel = attr(e, "AXSelectedChildren") as? [AXUIElement] ?? []
        if !sel.isEmpty { listElement = e; selCount = sel.count; return }
    }
    for k in kids(e) { findList(k, d + 1) }
}
findList(win, 0)
guard let list = listElement else {
    p("没有选中的文件（请先在访达里选中一个文件再跑）"); exit(3)
}
p("文件列表: \(role(list)) 选中 \(selCount) 项")

guard let sel = attr(list, "AXSelectedChildren") as? [AXUIElement], let firstRow = sel.first else { exit(3) }
p("第一个选中行: role=\(role(firstRow))  actions=\(acts(firstRow).joined(separator: ","))")
p("  该行 AXURL=\(attr(firstRow, "AXURL") as? String ?? "无")")

// 我们要替换的元素：如果有 AXShowMenu 就用行本身，否则用它里面第一个支持 AXShowMenu 的后代
var anchor: AXUIElement? = firstRow
if !acts(firstRow).contains("AXShowMenu") {
    func findMenuable(_ e: AXUIElement, _ d: Int) -> AXUIElement? {
        guard d < 6 else { return nil }
        if acts(e).contains("AXShowMenu") { return e }
        for k in kids(e) { if let f = findMenuable(k, d + 1) { return f } }
        return nil
    }
    anchor = findMenuable(firstRow, 0)
}
guard let anchor else { p("这一行及其子元素都不支持 AXShowMenu"); exit(4) }
p("锚点元素: role=\(role(anchor))")

guard let parent = attr(anchor, "AXParent").map({ $0 as! AXUIElement }) else { exit(5) }
guard let siblings = attr(parent, "AXChildren") as? [AXUIElement],
      let index = siblings.firstIndex(where: { CFEqual($0, anchor) }) else {
    p("找不到锚点在父节点中的位置"); exit(5)
}
p("父节点 role=\(role(parent)) 子节点 \(siblings.count) 个，锚点索引 \(index)")

// 造临时按钮
let size = CGSize(width: 60, height: 30)
let w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: size.width, height: size.height),
                 styleMask: [.borderless], backing: .buffered, defer: false)
w.isOpaque = false
w.backgroundColor = .clear
w.alphaValue = 0.01
w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)))
w.collectionBehavior = [.canJoinAllSpaces, .stationary]
let btn = NSButton(frame: NSRect(origin: .zero, size: size))
btn.title = ""
btn.isBordered = false
btn.bezelStyle = .regularSquare
btn.target = nil
w.contentView?.addSubview(btn)
w.orderFrontRegardless()

// 找按钮对应的 AXUIElement
func axElement(of view: NSView) -> AXUIElement? {
    let meApp = AXUIElementCreateApplication(getpid())
    func find(_ e: AXUIElement, _ d: Int) -> AXUIElement? {
        guard d < 12 else { return nil }
        for k in kids(e) {
            if acts(k).contains("AXPress") || role(k) == "AXButton" { return k }
            if let f = find(k, d + 1) { return f }
        }
        return nil
    }
    return find(meApp, 0)
}
guard let btnEl = axElement(of: btn) else { p("拿不到按钮的 AX 元素"); exit(6) }
p("按钮 AX: role=\(role(btnEl)) actions=\(acts(btnEl).joined(separator: ","))")

// 组

p("→ 系统是否提供 AXGroupCreate：\(String(describing: dlsym(UnsafeMutableRawPointer(bitPattern: -2), "AXGroupCreate")))")
p("→ 结论：如果上面是 nil，就没有可用的分组 API；只能直接替换 children")

// 尝试 1：直接把按钮塞进锚点的父节点（替换那一个位置）
let arr: [AXUIElement] = [anchor, btnEl]
let st = AXUIElementSetAttributeValue(parent, "AXChildren" as CFString, arr as NSArray)
p("尝试 1（直接往父节点塞两个元素）status=\(st.rawValue) \(st == .success ? "成功" : "失败")")

if st == .success {
    let after = attr(parent, "AXChildren") as? [AXUIElement] ?? []
    p("现在父节点有 \(after.count) 个子元素（原来 \(siblings.count)）")
}

// 尝试 2：给锚点加子元素
let st2 = AXUIElementSetAttributeValue(anchor, "AXChildren" as CFString, arr as NSArray)
p("尝试 2（给锚点加子元素）status=\(st2.rawValue)")

// 复原
let st3 = AXUIElementSetAttributeValue(parent, "AXChildren" as CFString, siblings as NSArray)
p("复原 status=\(st3.rawValue)")
w.orderOut(nil)

// 检查菜单是否可能被系统接管
p("--- sysprefs 里有没有「服务/快速操作」菜单可用 ---")
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
task.arguments = ["kMDItemContentType == 'com.apple.automator.quick-action'"]
_ = try? task.run()
task.waitUntilExit()
p("mdfind 退出码 \(task.terminationStatus)")
