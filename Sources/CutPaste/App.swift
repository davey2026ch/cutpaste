import Cocoa
import ApplicationServices

@main
enum AppMain {
    static func main() {
        Prefs.bootstrap()
        // 日志已关闭；这里顺手清掉旧版本留下的日志文件
        Log.removeLegacyLogFile()
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let menuBar = MenuBarController()
    private let keyTap = KeyTap()
    private var permissionTimer: Timer?
    private var lastTrusted: Bool?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.write("=== 剪切增强启动（macOS \(ProcessInfo.processInfo.operatingSystemVersionString)）===")

        menuBar.install()
        MenuBarControllerRef.shared = menuBar

        // 权限不能在启动瞬间判定（见 Permissions.accessibility 的注释），延迟一点再确认
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            let trusted = Permissions.accessibility
            self.lastTrusted = trusted
            Log.write("权限检查（启动后）：\(trusted ? "已授权" : "未授权")")
            if trusted {
                self.installKeyTap()
            } else {
                SettingsWindowController.shared.show()
                Permissions.requestAccessibility()
            }
        }

        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.watchPermissions() }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appDidActivate(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            // 系统服务入口（访达右键 → 服务/快速操作 → 剪切）
            ServiceProvider.install()
            // 收件箱：兼容旧的 .workflow 快速操作
            Inbox.shared.start()
            // 命令行参数（首次启动时用）
            Self.consumeCutArguments()
        }
    }

    /// 从命令行参数里取出 --cut 后面的一串路径，交给引擎执行剪切。
    /// 这条通道给「访达右键 → 剪切」的快速操作用。
    static func consumeCutArguments() {
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "--cut") else { return }
        let paths = Array(args[(idx + 1)...]).filter { !$0.hasPrefix("-") && $0.hasPrefix("/") }
        guard !paths.isEmpty else {
            Log.write("收到 --cut 但没有有效路径")
            return
        }
        Log.write("快速操作请求剪切：\(paths)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            CutEngine.shared.performFinderCut(paths: paths)
        }
    }

    /// 应用已经在运行时，又被 open -a 带参数唤起：实例会被系统拦到这个回调
    func application(_ application: NSApplication, open urls: [URL]) {
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "--cut") {
            let paths = Array(args[(idx + 1)...]).filter { !$0.hasPrefix("-") && $0.hasPrefix("/") }
            if !paths.isEmpty {
                Log.write("运行中被请求剪切：\(paths)")
                CutEngine.shared.performFinderCut(paths: paths)
                return
            }
        }
        _ = urls
    }

    func applicationWillTerminate(_ notification: Notification) {
        Ghost.clearOnExit()
        keyTap.stop()
        Log.write("=== 剪切增强退出 ===")
    }

    // MARK: - 键盘

    private func installKeyTap() {
        guard Permissions.accessibility else {
            Log.write("没有辅助功能权限，暂不安装键盘监听")
            return
        }
        keyTap.handler = { event in Self.route(event) }
        keyTap.start()
    }

    /// 只认 ⌘X 与 ⌘V；其它组合一律放行
    private static func route(_ event: CGEvent) -> Bool {
        let flags = event.flags
        let hasCommand = flags.contains(.maskCommand)
        let hasControl = flags.contains(.maskControl)
        let hasOption = flags.contains(.maskAlternate)
        let hasShift = flags.contains(.maskShift)
        let code = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))

        // ===== 备用路径：⌃⌘X =====
        // 右键菜单里的「剪切」在菜单最底部，屏幕小的时候会被裁掉，
        // 所以给一个不依赖菜单的入口：在访达选文件按 ⌃⌘X 效果完全一样。
        if hasControl, hasCommand, !hasOption, code == 7 {
            Log.write("收到 ⌃⌘X（备用剪切快捷键）")
            return CutEngine.shared.handleUserCut(event: event)
        }

        guard hasCommand, !hasControl, !hasOption else { return false }
        _ = hasShift

        switch code {
        case 7:
            Log.write("收到 ⌘X 按键")
            return CutEngine.shared.handleUserCut(event: event)
        case 9:
            Log.write("收到 ⌘V 按键")
            return CutEngine.shared.handleUserPaste(event: event)
        default:
            return false
        }
    }

    // MARK: - 权限 / 前台切换

    private func watchPermissions() {
        let trusted = Permissions.accessibility
        guard lastTrusted != trusted else { return }
        lastTrusted = trusted
        Log.write("辅助功能权限 → \(trusted)")
        menuBar.refresh()
        SettingsWindowController.shared.refresh()
        if trusted {
            keyTap.start()
        } else {
            keyTap.stop()
        }
    }

    @objc private func appDidActivate(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        if app.bundleIdentifier == "com.apple.finder" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                Ghost.refreshIfNeeded()
            }
        }
    }
}

/// 设置变化后统一刷新各处
enum AppServices {
    static func applyPrefsChange() {
        Log.write("设置已更新")
        MenuBarControllerRef.shared?.refresh()
        if !Prefs.showGhostMarker { Ghost.clear() }
        SettingsWindowController.shared.refresh()
    }
}

enum MenuBarControllerRef {
    static weak var shared: MenuBarController?
}
