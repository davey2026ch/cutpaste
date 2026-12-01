import Cocoa
import ApplicationServices

/// 访达的辅助功能查询工具。
///
/// 说明：早期版本这里还有一套「往访达菜单里注入按钮」的实现，
/// 但那套做法会反复改写访达的 AX 树（AXChildren），既拖慢访达，
/// 又会让系统的辅助功能调用返回 -25201/-25204，甚至干扰键盘监听，
/// 导致「右键剪切后按 ⌘V 不生效」。已整体移除。
///
/// 现在右键「剪切」走的是苹果官方的「快速操作」（见 Resources/剪切.workflow），
/// 本文件只保留「读取访达信息」这部分。
// MARK: - 访达查询

enum FinderProcess {
    static func runningApp() -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" }
    }

    static func pid() -> pid_t? { runningApp()?.processIdentifier }

    /// 鼠标当前落在哪个访达窗口里（取最上层的那个标准窗口）
    static func windowUnderMouse(_ windows: [AXUIElement]) -> AXUIElement? {
        guard let mouse = CGEvent(source: nil)?.location else { return nil }
        // AXWindows 的顺序就是「从最前到最后」，所以第一个命中的就是最上层窗口
        for w in windows {
            guard (AX.string(w, "AXSubrole") ?? "") == "AXStandardWindow",
                  let frame = AX.frame(w) else { continue }
            if frame.contains(mouse) { return w }
        }
        return nil
    }

    /// 取访达的「主窗口」。
    /// 坑：AXFocusedWindow 在访达不是前台时会返回 nil，
    /// 而从 AXWindows 里取第一个又可能拿到搜索窗口 / 桌面这种空壳窗口。
    /// 所以按「聚焦窗口 → 第一个标准窗口（有标题的）→ 第一个」的顺序取。
    static func mainWindow() -> AXUIElement? {
        guard let pid = pid() else { return nil }
        let axApp = AXUIElementCreateApplication(pid)
        let windows = AX.copy(axApp, "AXWindows") as? [AXUIElement] ?? []

        // 优先用「鼠标当前所在的那个访达窗口」。
        // 为什么：用户开了多个访达窗口时，AXFocusedWindow 可能指向另一个窗口
        // （比如他刚在别处点过），但用户眼睛看的是鼠标所在的那个。
        // 用鼠标位置判断，和用户的直觉一致。
        if let underMouse = windowUnderMouse(windows) { return underMouse }

        if let focused = AX.copy(axApp, "AXFocusedWindow") as! AXUIElement? {
            return focused
        }
        guard let windows = AX.copy(axApp, "AXWindows") as? [AXUIElement] else { return nil }
        // 优先有标题的标准窗口
        for w in windows {
            let subrole = AX.string(w, "AXSubrole") ?? ""
            let title = AX.string(w, "AXTitle") ?? ""
            if subrole == "AXStandardWindow" && !title.isEmpty { return w }
        }
        for w in windows where (AX.string(w, "AXSubrole") ?? "") == "AXStandardWindow" {
            return w
        }
        return windows.first
    }

    /// 文件列表容器：图标视图是 AXList/AXCollectionList，列表视图是 AXOutline，分栏是 AXBrowser
    static func fileListContainer(in window: AXUIElement) -> AXUIElement? {
        var found: AXUIElement?
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard depth < 10, found == nil else { return }
            let role = AX.string(e, "AXRole") ?? ""
            let subrole = AX.string(e, "AXSubrole") ?? ""
            let description = AX.string(e, "AXDescription") ?? ""

            if role == "AXList", subrole == "AXCollectionList" {
                found = e; return
            }
            if role == "AXOutline", description != "边栏", AX.hasAction(e, "AXShowMenu") {
                found = e; return
            }
            if role == "AXBrowser" { found = e; return }

            for child in AX.children(e) { walk(child, depth + 1) }
        }
        walk(window, 0)
        return found
    }

    /// 读选中的文件路径。
    ///
    /// 坑：访达给的 AXURL 可能是 `file:///.file/id=...` 这种「文件引用 URL」，
    /// 它在沙盒/非特权进程里解析不出来（CFURLCreateFilePathURL 会失败）。
    /// 所以这里用「多层兜底」：
    ///   1. 能直接解析出真实路径就用（普通 file:// URL）
    ///   2. 用「当前窗口目录 + AXFilename」拼（最可靠，实测可用）
    ///   3. 同目录下按文件名模糊匹配
    static func selectedPaths() -> [String] {
        guard let window = mainWindow() else { return [] }
        let container = fileListContainer(in: window)
        var results: [String] = []

        // 当前窗口目录（拼路径的基准）
        let folder = windowFolder(window)

        func filenameOf(_ e: AXUIElement) -> String? {
            if let n = AX.copy(e, "AXFilename") as? String, !n.isEmpty { return n }
            return nil
        }

        /// 从一个元素里挖出文件路径：先试 URL，再试「目录 + 文件名」
        func pathOf(_ e: AXUIElement) -> String? {
            // 1. 直接 URL（普通 file:// 路径）
            if let url = (AX.copy(e, "AXURL") as? URL) ?? (AX.copy(e, "AXURL") as? String).flatMap({ URL(string: $0) }) {
                if let p = resolvePath(url) { return p }
            }
            // 2. 目录 + 文件名
            if let name = filenameOf(e), let folder {
                let candidate = folder.appendingPathComponent(name).path
                if FileManager.default.fileExists(atPath: candidate) { return candidate }
            }
            return nil
        }

        /// 递归找：元素自身没有，就往下找（图标视图里 URL 挂在内层 AXImage 上）
        func deepPath(_ e: AXUIElement, depth: Int) -> String? {
            if let p = pathOf(e) { return p }
            guard depth < 4 else { return nil }
            for child in AX.children(e) {
                if let p = deepPath(child, depth: depth + 1) { return p }
            }
            return nil
        }

        if let container {
            // 优先用 AXSelectedChildren
            if let selected = AX.copy(container, "AXSelectedChildren") as? [AXUIElement] {
                for row in selected {
                    if let p = deepPath(row, depth: 0) { results.append(p) }
                }
            }
            // 兜底：挨个看图标自己的 AXSelected
            if results.isEmpty {
                func walkSelected(_ e: AXUIElement, _ depth: Int) {
                    guard depth < 6, results.count < 500 else { return }
                    if (AX.copy(e, "AXSelected") as? Bool) == true, let p = pathOf(e) {
                        results.append(p)
                    }
                    for child in AX.children(e) { walkSelected(child, depth + 1) }
                }
                walkSelected(container, 0)
            }
        }

        // 去重并过滤掉明显错误的（根目录）
        var seen = Set<String>()
        return results.filter { p in
            guard p != "/", p.hasPrefix("/") else { return false }
            return seen.insert(p).inserted
        }
    }

    /// 当前访达窗口正在显示哪个目录
    static func windowFolder(_ window: AXUIElement) -> URL? {
        // 1. AXDocument 最准
        if let url = AX.copy(window, "AXDocument") as? URL, let p = resolvePath(url) {
            return URL(fileURLWithPath: p, isDirectory: true)
        }
        if let s = AX.copy(window, "AXDocument") as? String, let url = URL(string: s), let p = resolvePath(url) {
            return URL(fileURLWithPath: p, isDirectory: true)
        }
        // 2. 用窗口标题反查常见目录
        if let title = AX.copy(window, "AXTitle") as? String, !title.isEmpty {
            if let u = folderByTitle(title) { return u }
        }
        return nil
    }

    /// 用文件夹名反查目录：先查已知位置，再问聚焦索引
    static func folderByTitle(_ title: String) -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let bases = [home, home + "/Documents", home + "/Desktop", home + "/Downloads",
                     home + "/Movies", home + "/Music", home + "/Pictures", "/tmp", "/Applications", "/Volumes"]
        for base in bases {
            let candidate = (base as NSString).appendingPathComponent(title)
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate, isDirectory: &isDir), isDir.boolValue {
                return URL(fileURLWithPath: candidate, isDirectory: true)
            }
        }
        // 聚焦索引兜底（同名的可能很多，取第一个目录）
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        task.arguments = ["-onlyin", home, "kMDItemFSName == '\(title)' && kMDItemContentType == 'public.folder'"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return nil }
        task.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        if let text = String(data: data, encoding: .utf8) {
            for line in text.split(separator: "\n") where !line.isEmpty {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: String(line), isDirectory: &isDir), isDir.boolValue {
                    return URL(fileURLWithPath: String(line), isDirectory: true)
                }
            }
        }
        return nil
    }

    /// 当前访达窗口显示的文件夹（决定 ⌘V 的目标）
    static func currentFolder() -> URL? {
        guard let window = mainWindow() else { return nil }

        // 1. 窗口的 AXDocument —— 最准
        if let doc = AX.copy(window, "AXDocument") as? URL { return normalize(doc) }
        if let s = AX.copy(window, "AXDocument") as? String, !s.isEmpty {
            if s.hasPrefix("file://"), let u = URL(string: s) { return normalize(u) }
            if s.hasPrefix("/") { return normalize(URL(fileURLWithPath: s)) }
        }

        // 2. 用窗口标题反查目录（对「空文件夹」也有效，这是第 3 步的补充）
        if let title = AX.copy(window, "AXTitle") as? String, !title.isEmpty,
           let byTitle = folderByTitle(title) {
            return byTitle
        }

        // 3. 从列表里第一个可见项目的父目录倒推（空文件夹时这一步没结果）
        if let container = fileListContainer(in: window) {
            func walk(_ e: AXUIElement, _ depth: Int) -> URL? {
                guard depth < 6 else { return nil }
                if let u = AX.copy(e, "AXURL") as? URL, u.isFileURL {
                    return u.deletingLastPathComponent()
                }
                if let s = AX.copy(e, "AXURL") as? String, s.hasPrefix("/") {
                    return URL(fileURLWithPath: s).deletingLastPathComponent()
                }
                for child in AX.children(e) {
                    if let found = walk(child, depth + 1) { return found }
                }
                return nil
            }
            if let found = walk(container, 0) { return found }
        }

        // 4. 问访达自己（需要「自动化」权限，没有就跳过）
        if let script = NSAppleScript(source: "tell application \"Finder\" to get POSIX path of (target of front window as alias)") {
            var error: NSDictionary?
            let result = script.executeAndReturnError(&error)
            if error == nil, let path = result.stringValue, !path.isEmpty {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        }
        return nil
    }

    /// 把访达的 AXURL 解析成真实文件路径
    /// - `.file/id=...` 这种内部形式用 FileManager 的 displayName 反查
    static func resolvePath(_ url: URL) -> String? {
        let raw = url.absoluteString
        if raw.contains(".file/id=") {
            // FileManager 能把这种 URL 解析成具体位置
            let fm = FileManager.default
            if let attrs = try? fm.attributesOfItem(atPath: url.path) {
                _ = attrs
            }
            // 正确做法：用 URL 的 resourceValues 拿真实文件系统路径
            var mutable = url
            if let resolved = try? mutable.resourceValues(forKeys: [.fileResourceIdentifierKey, .nameKey]).name,
               !resolved.isEmpty {
                // 再用文件 ID 反查：枚举父目录不可行，改用 displayName + 上一级目录
                // 可靠路线：NSURL 的 fileSystemRepresentation 在 .file/id 下会给出真实路径
                let nsurl = url as NSURL
                if let rep = nsurl.fileSystemRepresentation as UnsafePointer<CChar>?, rep.pointee != 0 {
                    let path = String(cString: rep)
                    if path.hasPrefix("/") && path != "/" { return path }
                }
            }
            // 最后兜底：用 _AXUIElement 的 AXFilename 去父目录里找（调用方处理）
            return nil
        }
        guard url.isFileURL else { return nil }
        let path = url.path
        return path.isEmpty ? nil : path
    }

    private static func normalize(_ url: URL) -> URL {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return url }
        return isDir.boolValue ? url : url.deletingLastPathComponent()
    }
}
