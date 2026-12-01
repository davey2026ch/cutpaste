import Foundation
import AppKit
import UniformTypeIdentifiers

/// 一次「剪切」操作的内容来源
enum ClipSource: String, Codable {
    /// 文字剪贴板（⌘X 文本或右键「剪切」文本）
    case text = "text"
    /// 访达里选中的文件 / 文件夹
    case files = "files"
    /// 从访达拖到菜单栏图标上的文件
    case drag = "drag"
}

/// 扩展名 -> 类型映射表（不依赖 UTType，纯本地判断）
enum ExtTable {
    private static let folderLike: Set<String> = [
        "app", "bundle", "framework", "kext", "plugin", "appex", "xcodeproj", "xcworkspace",
        "lproj", "rtfd", "pkg", "mpkg", "photoslibrary", "sparsebundle", "playground"
    ]

    private static let image: Set<String> = [
        "png", "jpg", "jpeg", "gif", "bmp", "tiff", "tif", "heic", "heif", "webp", "icns",
        "psd", "svg", "raw", "cr2", "nef", "arw", "dng", "avif", "jxl"
    ]

    private static let video: Set<String> = [
        "mp4", "mov", "m4v", "avi", "mkv", "webm", "flv", "wmv", "mpg", "mpeg", "3gp", "ts"
    ]

    private static let audio: Set<String> = [
        "mp3", "wav", "aiff", "aif", "m4a", "aac", "flac", "ogg", "opus", "wma", "caf"
    ]

    private static let text: Set<String> = [
        "txt", "md", "markdown", "rtf", "html", "htm", "css", "js", "ts", "jsx", "tsx",
        "json", "xml", "yaml", "yml", "toml", "ini", "conf", "log", "csv", "tsv", "sh",
        "zsh", "bash", "py", "rb", "go", "rs", "swift", "c", "h", "m", "mm", "cpp", "hpp",
        "java", "kt", "php", "sql", "plist", "strings", "srt", "vtt", "tex", "env", "gitignore"
    ]

    private static let archive: Set<String> = [
        "zip", "rar", "7z", "tar", "gz", "bz2", "xz", "tgz", "dmg", "iso", "pkg", "mpkg"
    ]

    private static let office: Set<String> = [
        "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "keynote",
        "odt", "ods", "odp", "epub", "pdf"
    ]

    private static let code: Set<String> = [
        "swift", "c", "h", "m", "mm", "cpp", "hpp", "js", "ts", "jsx", "tsx", "py", "rb",
        "go", "rs", "java", "kt", "php", "sh", "zsh", "plist", "json", "xml", "yaml", "yml"
    ]

    static func isFolderLike(_ path: String) -> Bool {
        folderLike.contains(ext(path))
    }

    static func categorySymbol(for path: String) -> String {
        let e = ext(path)
        if image.contains(e) { return "photo" }
        if video.contains(e) { return "film" }
        if audio.contains(e) { return "waveform" }
        if archive.contains(e) { return "archivebox" }
        if office.contains(e) { return "doc.text" }
        if e == "pdf" { return "doc.richtext" }
        if code.contains(e) { return "chevron.left.forwardslash.chevron.right" }
        if text.contains(e) { return "doc.plaintext" }
        return "doc"
    }

    private static func ext(_ path: String) -> String {
        (path as NSString).pathExtension.lowercased()
    }
}

/// 文件信息快照（剪贴板里只有 URL 字符串，其余在此处补齐）
struct FileItem: Codable, Identifiable, Hashable {
    var path: String
    var isDirectory: Bool
    var size: Int64
    var modified: Date?

    var id: String { path }
    var url: URL { URL(fileURLWithPath: path) }
    var name: String { url.lastPathComponent }
    var exists: Bool { FileManager.default.fileExists(atPath: path) }

    /// 是否是可进入的普通目录（排除 .app 之类的包）
    var isPlainDirectory: Bool {
        isDirectory && !ExtTable.isFolderLike(path)
    }

    var symbol: String {
        if isDirectory {
            return ExtTable.isFolderLike(path) ? "app.badge.checkmark" : "folder.fill"
        }
        return ExtTable.categorySymbol(for: path)
    }

    static func make(path: String) -> FileItem? {
        guard !path.isEmpty else { return nil }
        let url = URL(fileURLWithPath: path)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { return nil }
        var size: Int64 = 0
        var modified: Date?
        if let attrs = try? FileManager.default.attributesOfItem(atPath: path) {
            size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            modified = attrs[.modificationDate] as? Date
        }
        return FileItem(path: path, isDirectory: isDir.boolValue, size: size, modified: modified)
    }
}

/// 剪贴板快照
struct ClipPayload: Codable {
    var source: ClipSource
    var text: String?
    var files: [FileItem]
    /// 记录剪切发生在哪个应用，用于给用户展示来源
    var originAppName: String?
    var originBundleID: String?
    var timestamp: Date

    init(source: ClipSource,
         text: String? = nil,
         files: [FileItem] = [],
         originAppName: String? = nil,
         originBundleID: String? = nil,
         timestamp: Date = Date()) {
        self.source = source
        self.text = text
        self.files = files
        self.originAppName = originAppName
        self.originBundleID = originBundleID
        self.timestamp = timestamp
    }

    var isEmpty: Bool {
        (text?.isEmpty ?? true) && files.isEmpty
    }

    var paneTip: String {
        switch source {
        case .text: return "文字"
        case .files: return "访达"
        case .drag: return "拖入"
        }
    }

    var summary: String {
        if source == .text {
            let t = (text ?? "").replacingOccurrences(of: "\n", with: " ")
            let clipped = t.count > 30 ? String(t.prefix(30)) + "…" : t
            return "文字：" + clipped
        }
        if files.count == 1 {
            return "文件：" + files[0].name
        }
        return "文件：" + (files.first?.name ?? "") + " 等 \(files.count) 项"
    }
}
