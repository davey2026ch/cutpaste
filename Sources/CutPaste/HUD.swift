import Cocoa

/// 屏幕底部浮层：提示「已剪切 / 已移动」等结果。
/// 独立窗口，不抢焦点（.nonactivatingPanel），鼠标可穿透，1.4 秒后自动淡出。
final class HUD {
    static let shared = HUD()

    private var window: NSPanel?
    private var label: NSTextField?
    private var icon: NSImageView?
    private var hideWork: DispatchWorkItem?
    private var shownAt = Date(timeIntervalSince1970: 0)

    /// - parameters:
    ///   - text: 主标题
    ///   - detail: 次要说明，可空
    ///   - iconName: SF Symbol 名
    ///   - warning: 是否用警示色
    func show(_ text: String, detail: String? = nil, iconName: String = "scissors", warning: Bool = false) {
        guard Prefs.showHUD else { return }
        DispatchQueue.main.async { self.present(text, detail: detail, iconName: iconName, warning: warning) }
    }

    /// 拷贝时的提示（可选）
    func flash(_ text: String, iconName: String = "scissors") {
        show(text, iconName: iconName)
    }

    private func present(_ text: String, detail: String?, iconName: String, warning: Bool) {
        let panel = ensureWindow()
        let accent: NSColor = warning ? .systemOrange : .controlAccentColor

        guard let content = panel.contentView else { return }
        content.layer?.backgroundColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(calibratedWhite: 0.16, alpha: 0.94)
                : NSColor(calibratedWhite: 0.99, alpha: 0.96)
        }.cgColor

        icon?.image = NSImage(systemSymbolName: iconName, accessibilityDescription: nil)
        icon?.contentTintColor = accent

        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingMiddle
        let titleAttrs: [NSAttributedString.Key: Any] = {
            var a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14, weight: .semibold),
                                                    .paragraphStyle: para]
            a[.foregroundColor] = NSColor.labelColor
            return a
        }()

        let attributed = NSMutableAttributedString(string: text, attributes: titleAttrs)
        if let detail, !detail.isEmpty {
            let dPara = NSMutableParagraphStyle()
            dPara.lineBreakMode = .byTruncatingMiddle
            let detailAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .regular),
                .paragraphStyle: dPara,
                .foregroundColor: NSColor.secondaryLabelColor
            ]
            attributed.append(NSAttributedString(string: "\n" + detail, attributes: detailAttrs))
        }
        label?.attributedStringValue = attributed

        // 按文字量算宽度
        let maxWidth: CGFloat = 360
        let fitting = attributed.boundingRect(with: NSSize(width: maxWidth, height: 200),
                                              options: [.usesLineFragmentOrigin, .usesFontLeading])
        let width = min(max(fitting.width + 78, 150), maxWidth + 78)
        let height = max(fitting.height + 24, 46)

        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let origin = NSPoint(x: visible.midX - width / 2,
                             y: visible.minY + 96)
        panel.setFrame(NSRect(origin: origin, size: NSSize(width: width, height: height)), display: false)
        content.frame = NSRect(origin: .zero, size: NSSize(width: width, height: height))

        icon?.frame = NSRect(x: 16, y: (height - 20) / 2, width: 20, height: 20)
        label?.frame = NSRect(x: 46, y: 10, width: width - 60, height: height - 20)

        content.layer?.cornerRadius = min(14, height / 2)
        content.layer?.shadowColor = NSColor.black.cgColor
        content.layer?.shadowOpacity = 0.18
        content.layer?.shadowRadius = 12
        content.layer?.shadowOffset = CGSize(width: 0, height: -2)

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        shownAt = Date()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            panel.animator().alphaValue = 1
        }

        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.dismiss() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
    }

    private func dismiss() {
        guard let panel = window else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
        })
    }

    private func ensureWindow() -> NSPanel {
        if let window { return window }

        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 46),
                            styleMask: [.nonactivatingPanel, .borderless],
                            backing: .buffered,
                            defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false

        let content = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 46))
        content.wantsLayer = true
        content.layer?.masksToBounds = false
        panel.contentView = content

        let iconView = NSImageView(frame: NSRect(x: 16, y: 13, width: 20, height: 20))
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        content.addSubview(iconView)
        icon = iconView

        let text = NSTextField(labelWithString: "")
        text.maximumNumberOfLines = 2
        text.lineBreakMode = .byTruncatingMiddle
        content.addSubview(text)
        label = text

        window = panel
        return panel
    }
}
