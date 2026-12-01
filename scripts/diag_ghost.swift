#!/usr/bin/env swift
// 诊断：找出访达里选中文件的 AX 结构，确定「哪一个属性、哪一个元素」能让图标变淡
import Cocoa
import ApplicationServices

setvbuf(stdout, nil, _IONBF, 0)

func attr(_ e: AXUIElement, _ k: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil
}
func attrNames(_ e: AXUIElement) -> [String] {
    var n: CFArray?
    _ = AXUIElementCopyAttributeNames(e, &n)
    return n as? [String] ?? []
}
func kids(_ e: AXUIElement) -> [AXUIElement] { attr(e, "AXChildren") as? [AXUIElement] ?? [] }
func role(_ e: AXUIElement) -> String { attr(e, "AXRole") as? String ?? "?" }
func label(_ e: AXUIElement) -> String {
    for k in ["AXTitle", "AXDescription", "AXValue", "AXDocument"] {
        if let s = attr(e, k) as? String, !s.isEmpty { return s }
    }
    return ""
}

guard let finder = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.finder" }) else {
    print("访达没运行"); exit(1)
}
let ax = AXUIElementCreateApplication(finder.processIdentifier)
guard let window = attr(ax, "AXFocusedWindow").map({ $0 as! AXUIElement }) else {
    print("没有访达窗口"); exit(2)
}

// 找图标视图里的「选中」元素
var selectedRoot: AXUIElement?
func findSelected(_ e: AXUIElement, _ d: Int) {
    guard d < 12, selectedRoot == nil else { return }
    for c in kids(e) {
        if let sel = attr(c, "AXSelected") as? Bool, sel {
            selectedRoot = c
            return
        }
        findSelected(c, d + 1)
    }
}
findSelected(window, 0)

guard let root = selectedRoot else {
    print("窗口里没有选中元素（请先在访达选中一个文件后重跑）")
    exit(3)
}

print("=== 选中元素的层级（从选中项往上 4 层）===")
var chain: [AXUIElement] = [root]
var cur: AXUIElement? = attr(root, "AXParent").map({ $0 as! AXUIElement })
while let c = cur, chain.count < 6 {
    chain.append(c)
    cur = attr(c, "AXParent").map({ $0 as! AXUIElement })
}

for (i, e) in chain.enumerated() {
    print("\n[\(i)] role=\(role(e)) label=\(label(e))")
    let names = attrNames(e)
    print("    属性: \(names.joined(separator: ","))")
    // 看有没有和「外观」相关的属性
    let visual = names.filter {
        $0.contains("Alpha") || $0.contains("Opacity") || $0.contains("Hidden") ||
        $0.contains("Enabled") || $0.contains("Selected") || $0.contains("Value")
    }
    for v in visual {
        print("      \(v) = \(String(describing: attr(e, v)))")
    }
}
