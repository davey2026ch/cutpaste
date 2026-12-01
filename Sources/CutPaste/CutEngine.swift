import Cocoa
import ApplicationServices

/// 核心动作：剪切 / 粘贴时变成移动 / 提交文字剪切
final class CutEngine {
    static let shared = CutEngine()

    // MARK: - 入口：用户按了 ⌘X（只读监听模式）

    /// 返回 true 表示这次 ⌘X 被我们接管了
    func handleUserCut(event: CGEvent) -> Bool {
        // 逐项体检：出问题时要能从日志看出卡在哪一步
        guard Prefs.enabled else { Log.write("⌘X 跳过：总开关关闭"); return false }
        guard Prefs.finderCut else { Log.write("⌘X 跳过：访达剪切关闭"); return false }
        guard Frontmost.isFinder else { Log.write("⌘X 跳过：前台不是访达（当前 \(Frontmost.bundleID)）"); return false }
        guard !Frontmost.isProtected else { Log.write("⌘X 跳过：受保护应用"); return false }
        guard !KeyRouter.focusedTextInput() else { Log.write("⌘X 跳过：焦点在文本输入框"); return false }
        guard KeyRouter.finderHasSelection() else { Log.write("⌘X 跳过：访达里没检测到选中文件"); return false }

        // 真的去取路径。取不到就不要接管——否则访达自己的 ⌘X 也被我们吃掉，用户会觉得"没反应"
        let paths = FinderProcess.selectedPaths()
        guard !paths.isEmpty else {
            Log.write("⌘X 跳过：取不到选中文件的具体路径")
            return false
        }

        Log.write("接管 ⌘X（访达选中文件）")
        DispatchQueue.main.async { self.performFinderCut(paths: paths) }
        return true
    }

    // MARK: - 入口：用户按了 ⌘V

    func handleUserPaste(event: CGEvent) -> Bool {
        guard Prefs.enabled else { return false }
        guard let session = CutSession.shared.current else { return false }

        if session.source == .text {
            // 文字剪切：剪贴板里已就位，放行即可；粘完后清掉标记
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Pasteboard.clearMarker() }
            return false
        }

        guard Frontmost.isFinder else {
            Log.write("⌘V 跳过：前台不是访达（\(Frontmost.bundleID)）")
            return false
        }
        guard !Frontmost.isProtected else {
            Log.write("⌘V 跳过：受保护应用")
            return false
        }
        guard !session.files.isEmpty else {
            Log.write("⌘V 跳过：待移动列表为空")
            return false
        }

        Log.write("接管 ⌘V（文件剪切 → 移动）")
        DispatchQueue.main.async { self.performPasteAsMove() }
        return true
    }

    // MARK: - 动作：在访达里执行「剪切」

    /// - parameter paths: 明确传入的选中路径（右键菜单走这里）；为空则自己读访达选区
    func performFinderCut(paths explicit: [String] = []) {
        let selection = explicit.isEmpty ? FinderProcess.selectedPaths() : explicit
        guard !selection.isEmpty else {
            HUD.shared.show("没有选中文件", iconName: "exclamationmark.circle", warning: true)
            return
        }
        let urls = selection.map { URL(fileURLWithPath: $0) }
        let items = urls.compactMap { FileItem.make(path: $0.path) }
        guard !items.isEmpty else {
            HUD.shared.show("文件已不存在", iconName: "exclamationmark.circle", warning: true)
            return
        }

        // 写入剪贴板：标准 fileURL + 我们的标记
        Pasteboard.writeCut(urls: urls)

        // 再让访达自己 ⌘C 一次：它会往剪贴板补上 Finder 私有的拖拽类型，
        // 这样 ⌘V 会被系统当成「移动」而不是「复制」。
        // 不用 changeCount 判断（同一秒内的两次变更会漏判），固定等一小会儿再补标记。
        AXKey.performCopy()
        usleep(120_000)
        // 万一访达的 ⌘C 覆盖掉了标记，补回来
        if !Pasteboard.hasMarker() { Pasteboard.writeCut(urls: urls) }

        let payload = ClipPayload(source: .files,
                                  files: items,
                                  originAppName: "访达",
                                  originBundleID: "com.apple.finder")
        CutSession.shared.begin(payload)

        // 视觉标记：待移动的图标变淡
        Ghost.mark(paths: urls.map(\.path))

        let name = items.count == 1 ? items[0].name : "\(items.count) 项"
        HUD.shared.show("已剪切 · \(name)",
                        detail: "到目标文件夹按 ⌘V 即可移动",
                        iconName: "scissors")
        Log.write("访达剪切完成：\(urls.map(\.lastPathComponent))")

        // 兜底：用户可能不是按 ⌘V，而是点访达菜单里的「粘贴」
        // （访达的粘贴菜单项只对粘贴板生效，不会把我们的「剪切」当成移动）
        startWatchingMenuPaste()
    }

    // MARK: - 动作：粘贴 → 移动

    func performPasteAsMove() {
        let session = CutSession.shared.current
        let sources = CutSession.shared.pendingFiles
        guard !sources.isEmpty else {
            CutSession.shared.cancel()
            return
        }
        guard Frontmost.isFinder else { return }

        guard let destination = FinderProcess.currentFolder() else {
            HUD.shared.show("没有可用的目标文件夹", iconName: "exclamationmark.circle", warning: true)
            return
        }

        // 所有源文件的父目录都等于目标目录 → 确实「原地粘贴」，不用动
        let destPath = destination.standardizedFileURL.resolvingSymlinksInPath().path
        let allInPlace = sources.allSatisfy {
            $0.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().path == destPath
        }
        if allInPlace {
            Ghost.clear()
            CutSession.shared.finishFiles()
            Pasteboard.clearMarker()
            HUD.shared.show("已经在目标位置了", iconName: "info.circle", warning: true)
            return
        }

        // 直接自己搬文件。
        // 曾经优先走「让访达执行粘贴」这一步（因为访达的私有拖拽剪贴能顺带完成移动），
        // 但实测那条路不稳定：剪贴板里的私有类型不一定齐全，访达会退化成「复制」，
        // 于是源文件还在原地。自己 moveItem 是确定性的：同盘重命名，跨盘复制后删源。
        _ = session
        // 注意：必须留在主线程执行。
        // 之前为了「大文件夹不卡界面」把这里丢到后台队列，结果 moveFiles 里的
        // 标签读写（NSURL 资源值）和 CutSession 状态更新都跨了线程，
        // 在部分机器上会静默失败——表现就是「目标有了副本、源却还在」。
        // moveItem 本身很快（同盘只是改目录项），跨盘时系统也在底层异步做，
        // 所以放主线程并不会真的卡住。
        moveFiles(sources, to: destination)
    }



    /// 自己搬文件：同盘 rename，跨盘由 FileManager 自动 copy+delete
    /// 兜底：用户可能不按 ⌘V，而是点访达菜单的「粘贴」。
    ///
    /// 这条路我们收不到按键，只能「看结果」：
    ///   1. 记下目标文件夹里已有的文件清单
    ///   2. 之后定期比较 → 一旦多出同名文件，说明用户粘贴了 → 把源文件删掉，完成「移动」
    ///   3. 文件消失（用户改主意 / 已移走）就停止
    ///
    /// 这样即使用户点菜单粘贴，最终结果也是「移动」而不是「复制」。
    private var pasteWatcher: Timer?
    /// 源文件 → 当初所在目录的内容快照
    private var watchState: [(source: URL, destination: URL, before: Set<String>)] = []

    func startWatchingMenuPaste() {
        stopWatchingMenuPaste()
        guard Prefs.enabled else { return }
        guard let session = CutSession.shared.current,
              session.source == .files, !session.files.isEmpty else { return }
        guard let destination = FinderProcess.currentFolder() else { return }

        let snapshot = Set((try? FileManager.default.contentsOfDirectory(atPath: destination.path)) ?? [])
        watchState = session.files.map { (URL(fileURLWithPath: $0.path), destination, snapshot) }
        Log.write("开始监测菜单粘贴：目标 \(destination.path)")

        let timer = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in
            self?.checkMenuPaste()
        }
        RunLoop.main.add(timer, forMode: .common)
        pasteWatcher = timer
    }

    func stopWatchingMenuPaste() {
        pasteWatcher?.invalidate()
        pasteWatcher = nil
        watchState.removeAll()
    }

    private func checkMenuPaste() {
        guard CutSession.shared.current != nil else {
            stopWatchingMenuPaste()
            return
        }
        // 切了文件夹就重新记基线
        guard let folder = FinderProcess.currentFolder() else { return }
        if watchState.first?.destination.path != folder.path {
            let snapshot = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            watchState = watchState.map { ($0.source, folder, snapshot) }
            return
        }

        let current = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        var moved: [URL] = []
        var stillThere: [(source: URL, destination: URL)] = []

        for entry in watchState {
            let name = entry.source.lastPathComponent
            guard FileManager.default.fileExists(atPath: entry.source.path) else { continue }
            if current.contains(name), !entry.before.contains(name) {
                // 目标里多出了同名文件 → 用户粘贴过了 → 删源，完成移动
                let copied = entry.destination.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: copied.path) {
                    moved.append(copied)
                    try? FileManager.default.removeItem(at: entry.source)
                    Log.write("菜单粘贴检测：\(name) 已复制到目标，删除源以完成移动")
                }
            } else {
                stillThere.append((entry.source, entry.destination))
            }
        }

        if !moved.isEmpty {
            Ghost.clear()
            Ghost.clearAt(paths: moved.map(\.path))
            CutSession.shared.finishFiles()
            Pasteboard.clearMarker()
            stopWatchingMenuPaste()
            let name = moved.count == 1 ? moved[0].lastPathComponent : "\(moved.count) 项"
            HUD.shared.show("已移动 · \(name)", detail: folder.lastPathComponent,
                            iconName: "arrow.turn.down.right")
        }
    }

    func moveFiles(_ sources: [URL], to destination: URL) {
        let fm = FileManager.default
        var moved: [URL] = []
        var failed: [(URL, String)] = []

        for source in sources {
            guard fm.fileExists(atPath: source.path) else {
                failed.append((source, "源文件不存在"))
                continue
            }
            // 文件夹特有风险：不能把文件夹移进它自己或它的子目录里（会得到 -1 / 循环引用）
            if isSameOrInside(destination, folder: source) {
                failed.append((source, "不能移动到它自己或它的子文件夹里"))
                Log.write("拒绝移动：目标 \(destination.path) 在源文件夹 \(source.path) 内部")
                continue
            }
            let target = uniqueURL(in: destination, name: source.lastPathComponent)
            do {
                try fm.moveItem(at: source, to: target)
                moved.append(target)
            } catch {
                failed.append((source, error.localizedDescription))
            }

            // 兜底校验：moveItem 报成功，但源文件居然还在（极少数情况下会这样）
            // 这种情况要主动删掉源，否则用户看到的就是「复制」而不是「移动」
            if fm.fileExists(atPath: source.path), fm.fileExists(atPath: target.path) {
                if (try? fm.removeItem(at: source)) != nil {
                    if !moved.contains(target) { moved.append(target) }
                } else {
                    failed.append((source, "移动后源文件仍在，且无法删除"))
                }
            }
        }

        // 先按「旧路径」清一次（移动失败的那些文件还在原位）
        Ghost.clear()
        // 再按「新路径」清一次（移动成功的文件标签还挂在身上）
        Ghost.clearAt(paths: moved.map(\.path))
        CutSession.shared.finishFiles()
        // 关键：不能只清标记。文件已经搬走，剪贴板里原来那份路径已经失效，
        // 必须换成新位置，否则用户再粘贴一次就会得到失效的文件地址。
        Pasteboard.replaceWithMovedFiles(moved)

        if failed.isEmpty && moved.isEmpty {
            Log.write("没有任何文件被移动")
        }
        if failed.isEmpty {
            let name = moved.count == 1 ? moved[0].lastPathComponent : "\(moved.count) 项"
            let icon = moved.count == 1 ? iconFor(moved[0]) : "arrow.turn.down.right"
            HUD.shared.show("已移动 · \(name)", detail: destination.lastPathComponent, iconName: icon)
            Log.write("自建移动完成：\(moved.map(\.path))")
        } else if moved.isEmpty {
            HUD.shared.show("移动失败", detail: failed.first?.1, iconName: "exclamationmark.triangle", warning: true)
            Log.write("移动失败：\(failed.map { "\($0.0.lastPathComponent): \($0.1)" })")
        } else {
            HUD.shared.show("部分移动失败", detail: "\(failed.count) 项未移动",
                            iconName: "exclamationmark.triangle", warning: true)
            Log.write("部分失败：\(failed.map { "\($0.0.lastPathComponent): \($0.1)" })")
        }
    }

    /// 单个项目移动完成后用哪个图标（文件夹用文件夹图标）
    private func iconFor(_ url: URL) -> String {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            return "folder.fill.badge.checkmark"
        }
        return "arrow.turn.down.right"
    }

    /// 判断 destination 是不是 source 本身或它的子目录
    private func isSameOrInside(_ destination: URL, folder source: URL) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isDir), isDir.boolValue else {
            return false   // 普通文件不会有这个风险
        }
        let destPath = destination.standardizedFileURL.resolvingSymlinksInPath().path
        let srcPath = source.standardizedFileURL.resolvingSymlinksInPath().path
        if destPath == srcPath { return true }
        return destPath.hasPrefix(srcPath.hasSuffix("/") ? srcPath : srcPath + "/")
    }

    private func uniqueURL(in folder: URL, name: String) -> URL {
        var candidate = folder.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: candidate.path) else { return candidate }
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var index = 2
        while true {
            let newName = ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)"
            candidate = folder.appendingPathComponent(newName)
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            index += 1
        }
    }

    // MARK: - 动作：文字剪切

    @discardableResult
    func performTextCut() -> Bool {
        let before = NSPasteboard.general.changeCount
        AXKey.performCopy()
        var waited = 0
        while NSPasteboard.general.changeCount == before && waited < 35 {
            usleep(10_000)
            waited += 1
        }
        guard let text = Pasteboard.text(), !text.isEmpty else {
            HUD.shared.show("没有选中文字", iconName: "exclamationmark.circle", warning: true)
            return false
        }
        Pasteboard.writeCut(text: text)
        CutSession.shared.begin(ClipPayload(source: .text, text: text,
                                            originAppName: Frontmost.app?.localizedName))
        HUD.shared.show("已剪切文字", detail: text.replacingOccurrences(of: "\n", with: " "),
                        iconName: "scissors")
        Log.write("文字剪切：\(text.count) 字符")
        return true
    }
}
