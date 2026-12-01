import Cocoa

/// 一次「剪切」的会话状态。
/// 有剪切待粘贴时，菜单栏图标和设置面板都会显示这块内容。
final class CutSession {
    static let shared = CutSession()

    private(set) var current: ClipPayload?
    /// 菜单栏 / 面板需要刷新时的回调
    var onChange: (() -> Void)?

    var isActive: Bool { current != nil }

    /// 文件剪切：⌘V 时要变成移动的那批文件
    var pendingFiles: [URL] {
        guard let c = current, c.source == .files || c.source == .drag else { return [] }
        return c.files.map(\.url)
    }

    var pendingText: String? {
        guard let c = current, c.source == .text else { return nil }
        return c.text
    }

    func begin(_ payload: ClipPayload) {
        current = payload
        onChange?()
    }

    /// 粘贴完成后清空（文字粘贴不清空，方便连续粘贴）
    func finishFiles() {
        guard let c = current, c.source == .files || c.source == .drag else { return }
        current = nil
        onChange?()
    }

    func cancel() {
        current = nil
        onChange?()
    }
}
