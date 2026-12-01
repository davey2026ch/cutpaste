import Cocoa
import ApplicationServices

// MARK: - 日志（默认完全关闭，不写任何文件）

/// 日志写入已关闭：不创建、不追加、不保留任何日志文件。
///
/// 保留 `Log.write(_:)` 这个函数名是为了不去改动 50 多处调用点，
/// 但它现在是一个空操作——调用它不会产生任何磁盘写入。
///
/// 如果以后排查问题需要临时打开，只有在启动前设置环境变量
/// `CUTPASTE_DEBUG=1` 时，才会把内容打到标准错误（终端可见），
/// **依然不落盘**。
enum Log {
    static var verbose: Bool {
        ProcessInfo.processInfo.environment["CUTPASTE_DEBUG"] == "1"
    }

    static func write(_ message: String) {
        // 只有在用户显式要求调试时才输出到终端，绝不写文件
        if verbose {
            FileHandle.standardError.write(Data(("[CutPaste] " + message + "\n").utf8))
        }
    }

    /// 保留空实现：以前用于清理超大日志，现在没有日志文件要清理
    static func trimIfNeeded() {}

    /// 删除历史遗留的日志文件（首次升级后调用一次）
    static func removeLegacyLogFile() {
        let legacy = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/CutPaste.log")
        try? FileManager.default.removeItem(at: legacy)
    }
}

// MARK: - 权限检查

enum Permissions {
    /// 辅助功能（监听 ⌘X / 模拟 ⌘V / 访达菜单注入都要它）
    ///
    /// 注意：不要直接用 AXIsProcessTrusted() 做启动判定。
    /// 应用刚启动的瞬间（第一次调用 NSApplication.run 之前）这个 API 可能返回 false，
    /// 而实际权限是有的——会造成「明明授权了却报没权限」的假象。
    /// 这里改用「真的去读一次访达的 AX 树」来判定，结论更可靠。
    static var accessibility: Bool {
        if AXIsProcessTrusted() { return true }
        return canReadOtherApp
    }

    /// 真刀真枪地读一次其它进程的辅助功能信息：能读到就说明权限确实生效
    static var canReadOtherApp: Bool {
        guard let finder = NSWorkspace.shared.runningApplications
            .first(where: { $0.bundleIdentifier == "com.apple.finder" }) else {
            // 访达没跑就没法探测，退回系统 API 的结论
            return AXIsProcessTrusted()
        }
        let element = AXUIElementCreateApplication(finder.processIdentifier)
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, "AXWindows" as CFString, &value)
        return status == .success
    }

    /// 自动化（仅用于 AppleScript 往访达菜单栏注入）
    static var automationFinder: Bool {
        let bundleID = "com.apple.finder"
        let data = bundleID.data(using: .utf8) ?? Data()
        guard let desc = data.withUnsafeBytes({ ptr -> AEAddressDesc? in
            var d = AEAddressDesc()
            let status = AECreateDesc(DescType(typeApplicationBundleID),
                                      ptr.baseAddress, data.count, &d)
            return status == noErr ? d : nil
        }) else { return false }
        var target = desc
        defer { AEDisposeDesc(&target) }
        let status = AEDeterminePermissionToAutomateTarget(&target, typeWildCard, typeWildCard, false)
        return status == noErr
    }

    static func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    static func openAutomationSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!
        NSWorkspace.shared.open(url)
    }

    /// 弹出系统授权对话框（用户点一下就会进到对应设置项）
    static func requestAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }
}

// MARK: - 前台应用

enum Frontmost {
    /// 当前最前的应用（排除我们自己）
    static var app: NSRunningApplication? {
        let me = NSRunningApplication.current
        if let ws = NSWorkspace.shared.frontmostApplication, ws.processIdentifier != me.processIdentifier {
            return ws
        }
        return NSWorkspace.shared.runningApplications.first {
            $0.isActive && $0.processIdentifier != me.processIdentifier
        }
    }

    static var bundleID: String { app?.bundleIdentifier ?? "" }

    static var isFinder: Bool {
        let id = bundleID
        return id == "com.apple.finder" || (app?.localizedName == "Finder")
    }

    /// 系统级「不可注入菜单」的应用：这类只支持 ⌘X
    static var isProtected: Bool {
        let id = bundleID
        let blocked = ["com.apple.SecurityAgent", "com.apple.loginwindow",
                       "com.apple.UserNotificationCenter", "com.apple.WindowManager",
                       "com.apple.systempreferences", "com.apple.controlcenter",
                       "com.apple.Spotlight", "com.apple.dock"]
        return blocked.contains { id.hasPrefix($0) }
    }
}

// MARK: - 辅助功能小工具

enum AX {
    static let systemWide = AXUIElementCreateSystemWide()

    static func copy(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return status == .success ? value : nil
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        copy(element, attribute) as? String
    }

    static func strings(_ element: AXUIElement, _ attribute: String) -> [String] {
        (copy(element, attribute) as? [String]) ?? []
    }

    static func children(_ element: AXUIElement) -> [AXUIElement] {
        (copy(element, "AXChildren") as? [AXUIElement]) ?? []
    }

    static var focusedApplication: AXUIElement? {
        if let v = copy(systemWide, "AXFocusedApplication") { return (v as! AXUIElement) }
        return nil
    }

    static var focusedElement: AXUIElement? {
        if let v = copy(systemWide, "AXFocusedUIElement") { return (v as! AXUIElement) }
        return nil
    }

    /// 轻量判断是否支持某个 action：只复制名字列表，不真的执行
    static func hasAction(_ element: AXUIElement, _ action: String) -> Bool {
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success,
              let list = names as? [String] else { return false }
        return list.contains(action)
    }

    static func perform(_ element: AXUIElement, _ action: String) -> Bool {
        AXUIElementPerformAction(element, action as CFString) == .success
    }

    static func setPoint(_ element: AXUIElement, x: CGFloat, y: CGFloat) -> Bool {
        var p = CGPoint(x: x, y: y)
        guard let value = AXValueCreate(.cgPoint, &p) else { return false }
        return AXUIElementSetAttributeValue(element, "AXPosition" as CFString, value) == .success
    }

    static func setSize(_ element: AXUIElement, w: CGFloat, h: CGFloat) -> Bool {
        var s = CGSize(width: w, height: h)
        guard let value = AXValueCreate(.cgSize, &s) else { return false }
        return AXUIElementSetAttributeValue(element, "AXSize" as CFString, value) == .success
    }

    static func position(_ element: AXUIElement) -> CGPoint? {
        guard let v = copy(element, "AXPosition") else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(v as! AXValue, .cgPoint, &p) ? p : nil
    }

    static func size(_ element: AXUIElement) -> CGSize? {
        guard let v = copy(element, "AXSize") else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(v as! AXValue, .cgSize, &s) ? s : nil
    }

    static func frame(_ element: AXUIElement) -> CGRect? {
        guard let p = position(element), let s = size(element) else { return nil }
        return CGRect(origin: p, size: s)
    }

    static func parent(of element: AXUIElement) -> AXUIElement? {
        copy(element, "AXParent") as! AXUIElement?
    }

    static func hitTest(x: CGFloat, y: CGFloat) -> AXUIElement? {
        var out: AXUIElement?
        return AXUIElementCopyElementAtPosition(systemWide, Float(x), Float(y), &out) == .success ? out : nil
    }

    /// 判断元素是不是「文本输入区」：可编辑的文本框 / 多行文本区
    static func isTextInput(_ element: AXUIElement) -> Bool {
        let role = string(element, "AXRole") ?? ""
        let subrole = string(element, "AXSubrole") ?? ""
        guard ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role) || subrole == "AXTextField" else {
            return false
        }
        if role == "AXTextField" || role == "AXTextArea" {
            if let editable = copy(element, "AXEditable") as? Bool { return editable }
            return true
        }
        return copy(element, "AXEditable") as? Bool ?? false
    }

    /// 元素（或它的祖先）是不是网页视图里的可编辑区
    static func isWebEditable(_ element: AXUIElement) -> Bool {
        var current: AXUIElement? = element
        var depth = 0
        while let e = current, depth < 6 {
            let role = string(e, "AXRole") ?? ""
            if role == "AXWebArea" { return false }
            if copy(e, "AXEditable") as? Bool == true { return true }
            if hasAction(e, "AXEndTextEditing") || hasAction(e, "AXInsertText") { return false }
            current = parent(of: e)
            depth += 1
        }
        return false
    }
}

// MARK: - 坐标工具

enum ScreenGeom {
    /// 系统主屏高度（左上角原点坐标系与 AppKit 坐标系的换算基准）
    static var height: CGFloat { NSScreen.screens.first?.frame.height ?? 1080 }

    static func appKit(fromTopLeft p: CGPoint) -> NSPoint {
        NSPoint(x: p.x, y: height - p.y)
    }

    static func topLeft(fromAppKit p: NSPoint) -> CGPoint {
        CGPoint(x: p.x, y: height - p.y)
    }

    static var mouseTopLeft: CGPoint {
        topLeft(fromAppKit: NSEvent.mouseLocation)
    }
}
