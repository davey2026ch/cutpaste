import Cocoa

/// 系统「服务」入口：访达右键 → 服务/快速操作 → 剪切
///
/// 这套机制和 .workflow 快速操作不同：
/// 服务由应用**自己**处理，系统把选中的路径通过 NSPasteboard（类型 NSFilenamesPboardType）
/// 递给我们，我们直接执行剪切。不依赖 Automator，也不依赖脚本能否被系统执行。
final class ServiceProvider: NSObject {

    /// 必须在启动时注册，且名字要和 Info.plist 里 NSPortName 一致
    static func install() {
        NSApp.servicesProvider = ServiceProvider.shared
        // 让系统刷新服务列表
        NSUpdateDynamicServices()
        Log.write("服务入口已注册（NSPortName=CutPasteService）")
    }

    static let shared = ServiceProvider()

    /// 系统服务回调。方法名对应 Info.plist 里的 NSMessage
    /// 系统把选中的文件/文件夹以文件列表形式放到 pasteboard 上
    @objc func cutFromFinder(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let paths = ServiceProvider.paths(from: pasteboard)
        Log.write("服务被调用：\(paths.count) 项 \(paths)")

        guard !paths.isEmpty else {
            error.pointee = "没有拿到选中的文件" as NSString
            return
        }

        DispatchQueue.main.async {
            CutEngine.shared.performFinderCut(paths: paths)
        }
    }

    /// 从服务剪贴板里取出路径（兼容多种类型）
    static func paths(from pasteboard: NSPasteboard) -> [String] {
        var paths: [String] = []

        // 1. 标准文件列表类型
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                            options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            paths = urls.map(\.path)
        }

        // 2. 老的 NSFilenamesPboardType
        if paths.isEmpty,
           let list = pasteboard.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String] {
            paths = list
        }

        // 3. 逐项读 fileURL
        if paths.isEmpty {
            for item in pasteboard.pasteboardItems ?? [] {
                if let s = item.string(forType: .fileURL), let u = URL(string: s) {
                    paths.append(u.path)
                }
            }
        }

        return paths.filter { $0.hasPrefix("/") }
    }
}
