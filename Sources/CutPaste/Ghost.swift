import Cocoa
import ApplicationServices

/// 「待剪切」的视觉标记。
///
/// 为什么不用「变淡」：实测访达的图标元素（AXImage）根本没有 AXAlpha 属性，
/// 改 AXEnabled 也不影响外观——这条路走不通。
///
/// 改用访达自带的「标签」：给待剪切的文件打一个专属标签，
/// 访达会在图标上画出颜色条。这是系统原生能力，稳定、看得见、可撤销，
/// 而且文件被移走后标签也跟着走，用户能清楚知道「哪几个文件正被我拿着」。
enum Ghost {

    private static var markedPaths: [String] = []

    enum Tag {
        /// 专属标签名，避免和用户自己的标签混淆
        static let name = "剪切增强·待粘贴"
        /// 颜色索引：0 无 / 1 灰 / 2 绿 / 3 紫 / 4 蓝 / 5 黄 / 6 红 / 7 橙
        static let color = 7
        /// 访达真正认识的写法：名称 + 换行 + 颜色索引
        static var raw: String { "\(name)\n\(color)" }
    }

    /// 给这些文件打标签
    static func mark(paths: [String]) {
        guard Prefs.showGhostMarker, !paths.isEmpty else { return }
        clear()

        var done = 0
        for path in paths where FileManager.default.fileExists(atPath: path) {
            guard var tags = readTags(path) else { continue }
            if tags.contains(where: { $0 == Tag.name || $0 == Tag.raw }) {
                markedPaths.append(path)
                done += 1
                continue
            }
            tags.append(Tag.raw)
            if writeTags(path, tags) {
                markedPaths.append(path)
                done += 1
            }
        }
        Log.write("已给 \(done)/\(paths.count) 个文件打上「\(Tag.name)」标签")
    }

    /// 撤掉标签（粘贴完成或取消时调用）
    static func clear() {
        guard !markedPaths.isEmpty else { return }
        var done = 0
        for path in markedPaths {
            guard var tags = readTags(path) else { continue }
            let before = tags.count
            tags.removeAll { $0 == Tag.name || $0 == Tag.raw || $0.hasPrefix(Tag.name + "\n") }
            guard tags.count != before else { continue }
            if writeTags(path, tags) { done += 1 }
        }
        Log.write("已撤掉 \(done) 个文件的标签")
        markedPaths.removeAll()
    }

    static func refreshIfNeeded() {
        // 标签是持久的，不需要刷新
    }

    /// 文件被移动到新位置后，按新路径撤标签
    /// （文件搬走后旧路径就查不到了，必须在移动完成后用新路径清一次）
    static func clearAt(paths: [String]) {
        var done = 0
        for path in paths {
            guard var tags = readTags(path) else { continue }
            let before = tags.count
            tags.removeAll { $0 == Tag.name || $0.hasPrefix(Tag.name + "\n") }
            guard tags.count != before else { continue }
            if writeTags(path, tags) { done += 1 }
        }
        if done > 0 { Log.write("已撤掉 \(done) 个文件（新位置）的标签") }
        markedPaths.removeAll()
    }

    // MARK: - 读写标签

    private static func readTags(_ path: String) -> [String]? {
        let url = NSURL(fileURLWithPath: path)
        var value: AnyObject?
        guard (try? url.getResourceValue(&value, forKey: .tagNamesKey)) != nil else { return [] }
        // 系统返回的是纯名称，去掉颜色后缀便于比较
        return ((value as? [String]) ?? []).map { $0.components(separatedBy: "\n").first ?? $0 }
    }

    private static func writeTags(_ path: String, _ tags: [String]) -> Bool {
        let url = NSURL(fileURLWithPath: path)
        let value: AnyObject = tags as NSArray
        do {
            if tags.isEmpty {
                try url.setResourceValue(nil as AnyObject?, forKey: .tagNamesKey)
            } else {
                try url.setResourceValue(value, forKey: .tagNamesKey)
            }
            return true
        } catch {
            // 退回扩展属性写法，不依赖框架版本
            return writeTagsViaXattr(path, tags)
        }
    }

    /// 直接写 Finder 的标签扩展属性（plist 数组），兼容任何系统版本
    private static func writeTagsViaXattr(_ path: String, _ tags: [String]) -> Bool {
        let key = "com.apple.metadata:_kMDItemUserTags"
        if tags.isEmpty {
            return removexattr(path, key, 0) == 0 || errno == ENOATTR
        }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: tags,
                                                             format: .binary,
                                                             options: 0) else { return false }
        return data.withUnsafeBytes { buf -> Bool in
            guard let base = buf.baseAddress else { return false }
            return setxattr(path, key, base, data.count, 0, 0) == 0
        }
    }

    /// 应用退出 / 异常时兜底清理，避免标签留在文件上
    static func clearOnExit() { clear() }
}
