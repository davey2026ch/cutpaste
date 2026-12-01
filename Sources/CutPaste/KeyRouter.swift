import Cocoa
import ApplicationServices

/// 判断「用户这次按的键，应不应该被我们接管」
enum KeyRouter {

    /// 焦点元素是否「接收文字输入」：是的话 ⌘X 交给系统自己处理
    static func focusedTextInput() -> Bool {
        guard let focused = AX.focusedElement else { return false }
        if AX.isTextInput(focused) { return true }
        if let parent = AX.parent(of: focused), AX.isTextInput(parent) { return true }
        return false
    }

    /// 访达里当前是否选中了文件（侧边栏 / 搜索框获得焦点时不算）
    static func finderHasSelection() -> Bool {
        guard let pid = FinderProcess.pid() else { return false }
        let axApp = AXUIElementCreateApplication(pid)

        if let focused = AX.copy(axApp, "AXFocusedUIElement") as! AXUIElement? {
            if AX.isTextInput(focused) { return false }
        }
        // 用主窗口而非 AXFocusedWindow：访达非前台时后者是 nil，会导致「选中了却判断为没选」
        guard let window = FinderProcess.mainWindow() else { return false }

        func walk(_ element: AXUIElement, _ depth: Int) -> Bool {
            guard depth < 9 else { return false }
            let role = AX.string(element, "AXRole") ?? ""
            if ["AXOutline", "AXTable", "AXBrowser", "AXList"].contains(role) {
                let selected = (AX.copy(element, "AXSelectedChildren") as? [AXUIElement]) ?? []
                if !selected.isEmpty { return true }
            }
            for child in AX.children(element) {
                if walk(child, depth + 1) { return true }
            }
            return false
        }
        return walk(window, 0)
    }
}
