import Cocoa
import ServiceManagement

/// 设置面板：开关、权限、当前状态
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private var window: NSWindow?
    private var toggles: [String: NSButton] = [:]
    private var statusDot = NSView()
    private var statusText = NSTextField(labelWithString: "")
    private var pendingTitle = NSTextField(labelWithString: "")
    private var pendingDetail = NSTextField(labelWithString: "")
    private var permissionBox = NSBox()
    private var moveButton = NSButton()

    private struct RowSpec {
        let key: String
        let title: String
        let subtitle: String
    }

    private let specs: [RowSpec] = [
        RowSpec(key: Prefs.Keys.finderCut,
                title: "访达里按 ⌘X 剪切文件",
                subtitle: "选中文件后按 ⌘X，图标会变淡；到目标文件夹按 ⌘V 完成「移动」"),
        RowSpec(key: Prefs.Keys.rightClickFinder,
                title: "访达右键菜单里加「剪切」",
                subtitle: "在访达里右键文件，菜单里会多出一项「剪切」"),
        RowSpec(key: Prefs.Keys.textCut,
                title: "文字也用 ⌘X 剪切",
                subtitle: "行为与系统原本的 ⌘X 一致，只是会把剪切状态记下来"),
        RowSpec(key: Prefs.Keys.showGhostMarker,
                title: "给待剪切文件加淡色标记",
                subtitle: "让「已剪切、还没粘贴」的文件图标变淡，一眼看得见"),
        RowSpec(key: Prefs.Keys.showHUD,
                title: "显示底部提示",
                subtitle: "剪切、移动完成时在屏幕底部弹出短提示"),
        RowSpec(key: Prefs.Keys.launchAtLogin,
                title: "开机自动启动",
                subtitle: "登录后常驻菜单栏，随时可用")
    ]

    func show() {
        if window == nil { build() }
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - 构建

    private func build() {
        let width: CGFloat = 540
        let height: CGFloat = 660
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                           styleMask: [.titled, .closable],
                           backing: .buffered, defer: false)
        win.title = "剪切增强"
        win.delegate = self
        win.center()

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        let clip = FlippedClipView()
        clip.drawsBackground = false
        scroll.contentView = clip

        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 12
        root.edgeInsets = NSEdgeInsets(top: 18, left: 22, bottom: 22, right: 22)
        root.translatesAutoresizingMaskIntoConstraints = false
        clip.addSubview(root)
        win.contentView = scroll

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            root.topAnchor.constraint(equalTo: clip.topAnchor)
        ])

        let contentWidth = width - 44

        // ---- 状态条
        let statusBox = makeBox(fill: .controlBackgroundColor, border: nil)
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 5
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            statusDot.widthAnchor.constraint(equalToConstant: 10),
            statusDot.heightAnchor.constraint(equalToConstant: 10)
        ])
        statusText.font = .systemFont(ofSize: 13, weight: .medium)
        statusText.lineBreakMode = .byTruncatingTail

        let statusRow = NSView(frame: NSRect(x: 0, y: 0, width: contentWidth - 28, height: 20))
        statusDot.frame = NSRect(x: 0, y: 5, width: 10, height: 10)
        statusText.frame = NSRect(x: 19, y: 1, width: contentWidth - 50, height: 18)
        statusRow.addSubview(statusDot)
        statusRow.addSubview(statusText)
        statusBox.contentView = statusRow
        addFixed(root, statusBox, width: contentWidth, height: 44)

        // ---- 待粘贴
        let pending = makeBox(fill: .clear, border: .separatorColor)
        pendingTitle.font = .systemFont(ofSize: 12, weight: .semibold)
        pendingTitle.lineBreakMode = .byTruncatingMiddle
        pendingDetail.font = .systemFont(ofSize: 11)
        pendingDetail.textColor = .secondaryLabelColor
        pendingDetail.lineBreakMode = .byTruncatingMiddle

        let pview = NSView(frame: NSRect(x: 0, y: 0, width: contentWidth - 28, height: 36))
        pendingTitle.frame = NSRect(x: 0, y: 19, width: contentWidth - 28, height: 16)
        pendingDetail.frame = NSRect(x: 0, y: 1, width: contentWidth - 28, height: 15)
        pview.addSubview(pendingTitle)
        pview.addSubview(pendingDetail)
        pending.contentView = pview
        addFixed(root, pending, width: contentWidth, height: 60)

        // ---- 权限提示
        permissionBox = makeBox(fill: NSColor.systemOrange.withAlphaComponent(0.08),
                                border: NSColor.systemOrange.withAlphaComponent(0.45))
        let innerW = contentWidth - 28
        let pTitle = NSTextField(labelWithString: "还差一步：需要「辅助功能」权限")
        pTitle.font = .systemFont(ofSize: 12, weight: .semibold)
        pTitle.frame = NSRect(x: 0, y: 70, width: innerW, height: 16)

        let pBody = NSTextField(wrappingLabelWithString:
            "系统设置 → 隐私与安全性 → 辅助功能 → 勾选「剪切增强」。勾选后不用重启，本窗口会在两秒内自动变成「正在运行」。")
        pBody.font = .systemFont(ofSize: 11)
        pBody.textColor = .secondaryLabelColor
        pBody.frame = NSRect(x: 0, y: 26, width: innerW, height: 40)

        let pButton = NSButton(title: "打开系统设置", target: self, action: #selector(openAccessibility))
        pButton.bezelStyle = .rounded
        pButton.controlSize = .small
        pButton.frame = NSRect(x: 0, y: 0, width: 120, height: 22)

        let permView = NSView(frame: NSRect(x: 0, y: 0, width: innerW, height: 88))
        permView.addSubview(pTitle)
        permView.addSubview(pBody)
        permView.addSubview(pButton)
        permissionBox.contentView = permView
        addFixed(root, permissionBox, width: contentWidth, height: 112)

        // ---- 开关
        for spec in specs {
            let row = makeRow(spec, width: contentWidth)
            root.addArrangedSubview(row)
            row.translatesAutoresizingMaskIntoConstraints = false
            row.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
        }

        // ---- 底部按钮
        moveButton = NSButton(title: "现在就移动到当前访达文件夹", target: self, action: #selector(moveNow))
        moveButton.bezelStyle = .rounded
        let cancelButton = NSButton(title: "取消待粘贴", target: self, action: #selector(cancelPending))
        cancelButton.bezelStyle = .rounded
        let footer = NSStackView(views: [moveButton, cancelButton])
        footer.orientation = .horizontal
        footer.spacing = 10
        root.addArrangedSubview(footer)
        root.setCustomSpacing(18, after: footer)

        // ---- 说明
        let tip = NSTextField(wrappingLabelWithString:
            "用法：在访达选中文件 → ⌘X（图标变淡）→ 打开目标文件夹 → ⌘V 完成移动。\n"
            + "关掉这个窗口不影响使用，应用会一直在菜单栏待命。")
        tip.font = .systemFont(ofSize: 11)
        tip.textColor = .tertiaryLabelColor
        tip.preferredMaxLayoutWidth = contentWidth
        root.addArrangedSubview(tip)
        tip.translatesAutoresizingMaskIntoConstraints = false
        tip.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        window = win
    }

    private func makeBox(fill: NSColor, border: NSColor?) -> NSBox {
        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 10
        box.borderWidth = border == nil ? 0 : 1
        box.borderColor = border ?? .clear
        box.fillColor = fill
        box.contentViewMargins = NSSize(width: 14, height: 12)
        return box
    }

    /// 固定宽高加入（NSBox 包 NSView 时用，避免被挤扁）
    private func addFixed(_ stack: NSStackView, _ view: NSView, width: CGFloat, height: CGFloat) {
        stack.addArrangedSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: width),
            view.heightAnchor.constraint(equalToConstant: height)
        ])
    }

    private func addFull(_ stack: NSStackView, _ view: NSView, width: CGFloat) {
        stack.addArrangedSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalToConstant: width).isActive = true
    }

    private func makeRow(_ spec: RowSpec, width: CGFloat) -> NSView {
        let title = NSTextField(labelWithString: spec.title)
        title.font = .systemFont(ofSize: 13, weight: .medium)

        let subtitle = NSTextField(wrappingLabelWithString: spec.subtitle)
        subtitle.font = .systemFont(ofSize: 11)
        subtitle.textColor = .secondaryLabelColor
        subtitle.preferredMaxLayoutWidth = width - 40

        let stack = NSStackView(views: [title, subtitle])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.setContentHuggingPriority(.defaultLow, for: .horizontal)

        // 用复选框而不是 NSSwitch：这个系统上 NSSwitch 的「开」状态是灰的，看不出状态
        let toggle = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggleChanged(_:)))
        toggle.setButtonType(.switch)
        toggle.state = currentValue(spec.key) ? .on : .off
        toggle.identifier = NSUserInterfaceItemIdentifier(spec.key)
        toggle.setContentHuggingPriority(.required, for: .horizontal)
        toggle.setContentCompressionResistancePriority(.required, for: .horizontal)
        toggles[spec.key] = toggle

        let row = NSStackView(views: [toggle, stack])
        row.orientation = .horizontal
        row.distribution = .fill
        row.alignment = .top
        row.spacing = 9
        row.edgeInsets = NSEdgeInsets(top: 4, left: 2, bottom: 4, right: 0)
        return row
    }

    // MARK: - 刷新

    func refresh() {
        guard window != nil else { return }
        let trusted = Permissions.accessibility
        let enabled = Prefs.enabled

        statusDot.layer?.backgroundColor = (trusted && enabled)
            ? NSColor.systemGreen.cgColor : NSColor.systemOrange.cgColor
        if !trusted {
            statusText.stringValue = "尚未获得辅助功能权限 —— 还不能工作"
        } else if !enabled {
            statusText.stringValue = "已暂停（在菜单栏图标里可以恢复）"
        } else {
            statusText.stringValue = "正在运行 · 在访达按 ⌘X 即可剪切文件"
        }
        permissionBox.isHidden = trusted

        for (key, toggle) in toggles {
            let want: NSControl.StateValue = currentValue(key) ? .on : .off
            if toggle.state != want { toggle.state = want }
            toggle.isEnabled = trusted || key == Prefs.Keys.launchAtLogin
        }

        if let session = CutSession.shared.current {
            pendingTitle.stringValue = "待粘贴：" + session.summary
            pendingTitle.textColor = .labelColor
            pendingDetail.stringValue = sourceHint(session)
            moveButton.isEnabled = session.source == .files || session.source == .drag
        } else {
            pendingTitle.stringValue = "没有待粘贴的内容"
            pendingTitle.textColor = .secondaryLabelColor
            pendingDetail.stringValue = "在访达选中文件按 ⌘X，或右键选「剪切」，这里会显示当前拿着什么"
            moveButton.isEnabled = false
        }
    }

    private func sourceHint(_ session: ClipPayload) -> String {
        switch session.source {
        case .text: return "剪贴板里已经是这段文字，直接 ⌘V 就能粘贴"
        case .files, .drag: return "到目标文件夹按 ⌘V 完成移动，或点下方按钮立刻移动"
        }
    }

    private func currentValue(_ key: String) -> Bool {
        switch key {
        case Prefs.Keys.finderCut: return Prefs.finderCut
        case Prefs.Keys.textCut: return Prefs.textCut
        case Prefs.Keys.rightClickFinder: return Prefs.rightClickFinder
        case Prefs.Keys.showHUD: return Prefs.showHUD
        case Prefs.Keys.showGhostMarker: return Prefs.showGhostMarker
        case Prefs.Keys.launchAtLogin: return launchAtLoginEnabled()
        default: return UserDefaults.standard.bool(forKey: key)
        }
    }

    private func launchAtLoginEnabled() -> Bool {
        if #available(macOS 13, *) { return SMAppService.mainApp.status == .enabled }
        return false
    }

    // MARK: - 动作

    @objc private func toggleChanged(_ sender: NSButton) {
        guard let key = sender.identifier?.rawValue else { return }
        let on = sender.state == .on
        if key == Prefs.Keys.launchAtLogin {
            setLaunchAtLogin(on)
        } else {
            UserDefaults.standard.set(on, forKey: key)
        }
        Log.write("设置变更：\(key) = \(on)")
        AppServices.applyPrefsChange()
        refresh()
    }

    private func setLaunchAtLogin(_ on: Bool) {
        guard #available(macOS 13, *) else { return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            Log.write("开机启动 → \(on)")
        } catch {
            Log.write("开机启动设置失败：\(error.localizedDescription)")
            HUD.shared.show("开机启动设置失败", detail: error.localizedDescription,
                            iconName: "exclamationmark.triangle", warning: true)
        }
    }

    @objc private func openAccessibility() {
        Permissions.openAccessibilitySettings()
    }

    @objc private func moveNow() {
        guard let folder = FinderProcess.currentFolder() else {
            HUD.shared.show("请先在访达里打开目标文件夹", iconName: "questionmark.folder", warning: true)
            return
        }
        CutEngine.shared.moveFiles(CutSession.shared.pendingFiles, to: folder)
        refresh()
    }

    @objc private func cancelPending() {
        Ghost.clear()
        CutSession.shared.cancel()
        Pasteboard.clearMarker()
        HUD.shared.show("已取消剪切", iconName: "xmark.circle")
        refresh()
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        toggles.removeAll()
    }
}

/// 顶部对齐的裁剪视图
final class FlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}
