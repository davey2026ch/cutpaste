import Cocoa
import CoreGraphics

/// 键盘监听：安装一个「只观察、不全吞」的事件 tap。
/// - 只在不安全输入关闭时安装（否则系统根本不给事件）
/// - 通过回调返回值决定是否吞掉这次按键
final class KeyTap {
    /// 返回 true 表示「这次按键我们处理掉了，别再传给前台应用」
    var handler: ((CGEvent) -> Bool)?
    var onDisable: (() -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var consecutiveTimeouts = 0
    private var lastReinstall = Date(timeIntervalSince1970: 0)

    static let tagMask: CGEventFlags = []

    var isRunning: Bool { tap != nil }

    func start() {
        guard tap == nil else { return }
        let mask = (1 << CGEventType.keyDown.rawValue)
        // 用 raw pointer 传 self
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                           place: .headInsertEventTap,
                                           options: .defaultTap,
                                           eventsOfInterest: CGEventMask(mask),
                                           callback: { proxy, type, event, refcon -> Unmanaged<CGEvent>? in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<KeyTap>.fromOpaque(refcon).takeUnretainedValue()
            return me.handle(proxy: proxy, type: type, event: event)
        },
                                           userInfo: refcon) else {
            Log.write("键盘监听安装失败（可能没有辅助功能权限或处于安全输入）")
            return
        }

        tap = port
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        Log.write("键盘监听已启动")
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        Log.write("键盘监听已停止")
    }

    /// 系统可能因为超时把我们关掉，这里要能自愈
    func reinstallIfNeeded() {
        guard let tap, !CGEvent.tapIsEnabled(tap: tap) else { return }
        CGEvent.tapEnable(tap: tap, enable: true)
        Log.write("键盘监听被系统禁用，已重新启用")
    }

    private func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let passThrough = Unmanaged.passUnretained(event)

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // 回调太慢被系统停用：重启 tap，但限速避免死循环
            consecutiveTimeouts += 1
            Log.write("键盘 tap 被系统停用 (\(type.rawValue))，第 \(consecutiveTimeouts) 次")
            if Date().timeIntervalSince(lastReinstall) > 1 {
                lastReinstall = Date()
                if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            }
            return passThrough
        }

        guard type == .keyDown else { return passThrough }

        // 我们自己合成的按键：一律放行，绝不二次处理
        if event.getIntegerValueField(.eventSourceUserData) == KeySync.syntheticTag {
            return passThrough
        }
        // 兜底：用事件 PID 也挡一道。有的系统补丁会丢掉 userData 字段，
        // 只靠标记会漏，导致「自己发的 ⌘C/⌘X 又被自己拦」的死循环。
        let sourcePID = event.getIntegerValueField(.eventSourceUnixProcessID)
        if sourcePID == Int64(getpid()) {
            return passThrough
        }

        if let handler, handler(event) {
            return nil
        }
        return passThrough
    }
}
