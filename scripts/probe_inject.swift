import Cocoa
import ApplicationServices

// 独立验证：辅助功能菜单注入在本机是否可行
// 用法：probe_inject <目标进程名>  例如 TextEdit / Finder

let me = getpid()

func copyAttr(_ e: AXUIElement, _ k: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil
}

func elementOfView(_ view: NSView) -> AXUIElement? {
    let app = AXUIElementCreateApplication(me)
    func walk(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
        guard depth < 10 else { return nil }
        if let kids = copyAttr(e, "AXChildren") as? [AXUIElement] {
            for k in kids {
                if let r = copyAttr(k, "AXRole") as? String, r == "AXButton" { return k }
                if let f = walk(k, depth + 1) { return f }
            }
        }
        return nil
    }
    return walk(app, 0)
}

let args = CommandLine.arguments
let targetName = args.count > 1 ? args[1] : "TextEdit"

guard let target = NSWorkspace.shared.runningApplications.first(where: {
    ($0.localizedName ?? "") == targetName || ($0.bundleIdentifier ?? "") == targetName
}) else {
    print("找不到进程: \(targetName)；在跑的:")
    for a in NSWorkspace.shared.runningApplications { print("  ", a.localizedName ?? "", a.bundleIdentifier ?? "") }
    exit(1)
}

print("目标:", target.localizedName ?? "", target.bundleIdentifier ?? "", "pid", target.processIdentifier)
print("辅助功能:", AXIsProcessTrusted())

let appEl = AXUIElementCreateApplication(target.processIdentifier)

// 统计整棵树里有多少个可右键元素（验证遍历性能与数量）
var count = 0
var attachable = 0
var sample: [(String, String)] = []
func walk(_ e: AXUIElement, _ depth: Int) {
    guard depth <= 6 else { return }
    count += 1
    var names: CFArray?
    if AXUIElementCopyActionNames(e, &names) == .success, let list = names as? [String],
       list.contains("AXShowMenu"), attachable > 0 || true {
        attachable += 1
        if sample.count < 8 {
            let role = copyAttr(e, "AXRole") as? String ?? "?"
            let title = copyAttr(e, "AXTitle") as? String ?? ""
            let desc = copyAttr(e, "AXDescription") as? String ?? ""
            let val = copyAttr(e, "AXValue") as? String ?? ""
            sample.append((role, [title, desc, val].filter { !$0.isEmpty }.joined(separator: " | ")))
        }
    }
    if let kids = copyAttr(e, "AXChildren") as? [AXUIElement] {
        for k in kids { walk(k, depth + 1) }
    }
}
let t0 = Date()
walk(appEl, 0)
print("遍历 \(count) 个元素，其中带 AXShowMenu 的 \(attachable) 个，耗时 \(String(format: "%.1f", Date().timeIntervalSince(t0) * 1000)) ms")
for s in sample { print("   -", s.0, ":", s.1) }
