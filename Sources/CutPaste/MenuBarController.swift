import Cocoa

/// 菜单栏图标 + 下拉菜单
final class MenuBarController: NSObject, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()

    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let pendingLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let pasteItem = NSMenuItem(title: "移到当前访达文件夹", action: #selector(pasteNow), keyEquivalent: "")
    private let cancelItem = NSMenuItem(title: "取消待粘贴", action: #selector(cancelCut), keyEquivalent: "")
    private let pauseItem = NSMenuItem(title: "暂停", action: #selector(togglePause), keyEquivalent: "")
    private let permissionItem = NSMenuItem(title: "开启辅助功能权限…", action: #selector(fixPermission), keyEquivalent: "")
    private let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ",")
    private let quitItem = NSMenuItem(title: "退出", action: #selector(quit), keyEquivalent: "q")

    func install() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.menu = menu
        menu.delegate = self

        for item in [statusLine, pendingLine] {
            item.isEnabled = false
            menu.addItem(item)
        }
        menu.addItem(.separator())
        for item in [pasteItem, cancelItem, pauseItem, permissionItem, settingsItem, quitItem] {
            item.target = self
            menu.addItem(item)
            if item === cancelItem || item === permissionItem { menu.addItem(.separator()) }
        }

        CutSession.shared.onChange = { [weak self] in self?.refresh() }
        refresh()
    }

    func refresh() {
        let trusted = Permissions.accessibility
        let enabled = Prefs.enabled

        if !trusted {
            statusLine.title = "⚠️ 需要「辅助功能」权限"
        } else if !enabled {
            statusLine.title = "已暂停"
        } else {
            statusLine.title = "正在生效 · ⌘X 剪切 / ⌘V 移动"
        }

        if let session = CutSession.shared.current {
            pendingLine.title = "待粘贴：" + session.summary
            pendingLine.isHidden = false
            pasteItem.isHidden = !(session.source == .files || session.source == .drag)
            cancelItem.isHidden = false
        } else {
            pendingLine.title = "待粘贴：无"
            pendingLine.isHidden = true
            pasteItem.isHidden = true
            cancelItem.isHidden = true
        }

        pauseItem.title = enabled ? "暂停" : "恢复"
        permissionItem.isHidden = trusted

        if let button = statusItem.button {
            let symbol = !trusted ? "exclamationmark.triangle.fill" : (enabled ? "scissors" : "pause.circle")
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "剪切增强")
            button.image?.isTemplate = true
            button.toolTip = trusted ? (enabled ? "剪切增强：正在生效" : "剪切增强：已暂停") : "剪切增强：缺少权限"
        }
    }

    private func rebind(_ menu: NSMenu, _ selector: Selector) {
        for item in menu.items where item.action == selector { item.target = self }
    }

    @objc private func togglePause() {
        UserDefaults.standard.set(!Prefs.enabled, forKey: Prefs.Keys.enabled)
        AppServices.applyPrefsChange()
    }

    @objc private func cancelCut() {
        Ghost.clear()
        CutSession.shared.cancel()
        Pasteboard.clearMarker()
        HUD.shared.show("已取消剪切", iconName: "xmark.circle")
    }

    @objc private func pasteNow() {
        guard let folder = FinderProcess.currentFolder() else {
            HUD.shared.show("请先在访达里打开目标文件夹", iconName: "questionmark.folder", warning: true)
            return
        }
        CutEngine.shared.moveFiles(CutSession.shared.pendingFiles, to: folder)
    }

    @objc private func openSettings() { SettingsWindowController.shared.show() }

    @objc private func fixPermission() {
        Permissions.requestAccessibility()
        Permissions.openAccessibilitySettings()
    }

    @objc private func quit() { NSApp.terminate(nil) }

    func menuWillOpen(_ menu: NSMenu) {
        for item in menu.items where item.target == nil && item.action != nil {
            item.target = self
        }
        refresh()
    }
}
