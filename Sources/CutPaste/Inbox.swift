import Cocoa
import Foundation

/// 「快速操作」→ 应用的请求通道。
///
/// 为什么用文件而不是命令行参数：
/// 应用已经在运行时，`open -a App --args ...` 不会再传一次参数，
/// 但往一个固定目录里写文件是可靠的——应用只要盯着这个目录就行。
final class Inbox {

    static let shared = Inbox()

    private var dir: URL {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CutPaste/inbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    private var timer: Timer?
    private var seen: Set<String> = []

    func start() {
        // 先处理一遍遗留请求
        scan()
        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in self?.scan() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        Log.write("收件箱已监听：\(dir.path)")
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func scan() {
        guard Prefs.enabled, Prefs.finderCut else { return }
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }

        for name in names where name.hasSuffix(".request") {
            guard !seen.contains(name) else { continue }
            seen.insert(name)
            let url = dir.appendingPathComponent(name)
            defer { try? fm.removeItem(at: url) }

            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let paths = text
                .split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { $0.hasPrefix("/") }
            guard !paths.isEmpty else { continue }

            Log.write("收件箱收到剪切请求：\(paths)")
            DispatchQueue.main.async {
                CutEngine.shared.performFinderCut(paths: paths)
            }
        }

        // 清理过期的已处理记录，避免无限增长
        if seen.count > 200 { seen.removeAll() }
    }
}
