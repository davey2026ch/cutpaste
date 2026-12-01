import Cocoa

// 设置面板排版自检：直接复用应用的设置窗口，注入一条「待粘贴」状态后截图
// 用法：shot_settings <输出png> [--empty]

func shotSettingsMain() {
        let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/settings.png"
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Prefs.bootstrap()
    UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
    Prefs.bootstrap()

    // 造一个待粘贴状态，让界面显示「有任务」时的样子
    if !CommandLine.arguments.contains("--empty") {
        let items = ["/Users/davey/Documents/报告.pdf", "/Users/davey/Documents/图表.xlsx"]
            .compactMap { FileItem.make(path: $0) }
        let fake = ClipPayload(source: .files,
                               files: items.isEmpty ? [FileItem(path: "/Users/davey/Documents/a.pdf",
                                                                isDirectory: false, size: 1024, modified: Date())] : items,
                               originAppName: "访达",
                               originBundleID: "com.apple.finder")
        CutSession.shared.begin(fake)
    }

    SettingsWindowController.shared.show()

    // 等界面画完再截图
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
        guard let win = NSApp.windows.first(where: { $0.isVisible && $0.title == "剪切增强" }) else {
            print("没找到设置窗口，现有窗口：\(NSApp.windows.map { "\($0.title)/\($0.isVisible)" })")
            exit(1)
        }
        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] {
            for info in list {
                guard let owner = info[kCGWindowOwnerPID as String] as? Int, owner == Int(getpid()),
                      let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
                      (bounds["Height"] ?? 0) > 200 else { continue }
                if let wid = info[kCGWindowNumber as String] as? Int {
                    let task = Process()
                    task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    task.arguments = ["-o", "-x", "-l", "\(wid)", out]
                    try? task.run()
                    task.waitUntilExit()
                    print("已截图到 \(out)（窗口 \(Int(bounds["Width"] ?? 0))x\(Int(bounds["Height"] ?? 0))）")
                    exit(0)
                }
            }
        }
        _ = win
        print("没找到可见窗口")
        exit(1)
    }

    app.run()
}

