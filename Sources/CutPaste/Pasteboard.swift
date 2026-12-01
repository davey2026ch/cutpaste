import Cocoa

/// 剪贴板文件里有我们自己的标记，表示「这是一次剪切，等待粘贴时变成移动」
extension NSPasteboard.PasteboardType {
    static let cutPasteMarker = NSPasteboard.PasteboardType("com.mrpu.cutpaste.cut")
    /// 顺带放一份「文字版路径」方便部分应用识别
    static let cutPastePaths = NSPasteboard.PasteboardType("com.mrpu.cutpaste.paths")
}

/// 剪贴板读写：所有落板动作的唯一出口，保证「剪切标记」的写入与清理集中在一处
enum Pasteboard {
    /// 写入「剪切」状态：文件同时带标准 fileURL 和我们的标记
    @discardableResult
    static func writeCut(text: String) -> Bool {
        let pb = NSPasteboard.general
        pb.clearContents()
        let ok = pb.setString(text, forType: .string)
        appendMarker(to: pb)
        Log.write("剪贴板 ← 文字剪切 (\(text.count) 字符) ok=\(ok)")
        return ok
    }

    @discardableResult
    static func writeCut(urls: [URL]) -> Bool {
        let pb = NSPasteboard.general
        pb.clearContents()
        var ok = pb.writeObjects(urls as [NSURL])
        let joined = urls.map(\.path).joined(separator: "\n")
        if pb.setString(joined, forType: .string) { ok = true }
        appendMarker(to: pb)
        Log.write("剪贴板 ← 文件剪切 \(urls.count) 项 ok=\(ok)")
        return ok
    }

    private static func appendMarker(to pb: NSPasteboard) {
        guard let items = pb.pasteboardItems else { return }
        let stamp = ISO8601DateFormatter().string(from: Date())
        for item in items {
            item.setString(stamp, forType: .cutPasteMarker)
            item.setString(item.string(forType: .fileURL) ?? "text", forType: .cutPastePaths)
        }
    }

    /// 移动完成后调用：剪贴板里原来的路径已经失效（文件搬走了），
    /// 必须换成新位置的路径，否则再粘贴一次会得到一个指向不存在文件的地址，
    /// 接收方（微信、浏览器、记事本等）就显示成失效的 .fileloc 之类。
    ///
    /// - Parameter newURLs: 移动后文件的新位置；为空则直接清空剪贴板里的文件内容
    static func replaceWithMovedFiles(_ newURLs: [URL]) {
        let pb = NSPasteboard.general
        let real = newURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !real.isEmpty else {
            // 没有可用新路径：把剪贴板彻底清空，绝不留下失效地址
            pb.clearContents()
            Log.write("剪贴板已清空（避免留下失效路径）")
            return
        }
        pb.clearContents()
        _ = pb.writeObjects(real as [NSURL])
        let joined = real.map(\.path).joined(separator: "\n")
        _ = pb.setString(joined, forType: .string)
        Log.write("剪贴板已更新为新位置：\(real.map(\.lastPathComponent))")
    }

    /// 清掉剪切标记（粘贴完成后调用，避免同一份内容被反复当成「剪切」）
    static func clearMarker() {
        let pb = NSPasteboard.general
        guard hasMarker(pb) else { return }
        guard let items = pb.pasteboardItems else { return }
        // 只保留「真实数据」类型，去掉标记；文字和文件都原样留着
        var rebuilt: [NSPasteboardItem] = []
        for item in items {
            let kept = item.types.filter { $0 != .cutPasteMarker && $0 != .cutPastePaths }
            guard !kept.isEmpty else { continue }
            let fresh = NSPasteboardItem()
            for type in kept {
                if let data = item.data(forType: type) { fresh.setData(data, forType: type) }
            }
            rebuilt.append(fresh)
        }
        pb.clearContents()
        if !rebuilt.isEmpty { pb.writeObjects(rebuilt) }
        Log.write("剪贴板标记已清除")
    }

    static func hasMarker(_ pb: NSPasteboard = .general) -> Bool {
        guard let items = pb.pasteboardItems else { return false }
        return items.contains { $0.types.contains(.cutPasteMarker) }
    }

    /// 剪贴板内容是否真的有东西（避免覆盖掉用户想保留的内容）
    static func hasContent() -> Bool {
        !(NSPasteboard.general.pasteboardItems ?? []).isEmpty
    }

    static func fileURLs() -> [URL] {
        let pb = NSPasteboard.general
        guard let items = pb.pasteboardItems else { return [] }
        var seen = Set<String>()
        var result: [URL] = []
        for item in items {
            let candidates = [NSPasteboard.PasteboardType.fileURL,
                              NSPasteboard.PasteboardType("public.file-url"),
                              NSPasteboard.PasteboardType("NSFilenamesPboardType")]
            for type in candidates {
                guard let str = item.string(forType: type) else { continue }
                if type.rawValue == "NSFilenamesPboardType" {
                    if let data = str.data(using: .utf8),
                       let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String] {
                        for path in list where seen.insert(path).inserted {
                            result.append(URL(fileURLWithPath: path))
                        }
                    }
                    continue
                }
                guard let url = URL(string: str), url.isFileURL else { continue }
                if seen.insert(url.path).inserted { result.append(url) }
            }
        }
        return result
    }

    static func text() -> String? {
        NSPasteboard.general.string(forType: .string)
    }
}
