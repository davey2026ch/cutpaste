import Foundation

/// 用户可调设置，全部存 UserDefaults。
/// 每次读取都直接命中 UserDefaults（内存缓存，开销可忽略），
/// 这样设置面板里一改就立刻生效，不需要任何通知机制。
enum Prefs {
    private static let d = UserDefaults.standard

    private static func registerDefaults() {
        d.register(defaults: [
            Keys.enabled: true,
            Keys.finderCut: true,
            Keys.textCut: true,
            Keys.autoPaste: true,
            Keys.showHUD: true,
            Keys.rightClickFinder: true,
            Keys.rightClickText: true,
            Keys.dragToIcon: true,
            Keys.version: 1
        ])
    }

    enum Keys {
        static let enabled = "enabled"
        static let finderCut = "finderCut"
        static let textCut = "textCut"
        static let autoPaste = "autoPaste"
        static let showHUD = "showHUD"
        static let rightClickFinder = "rightClickFinder"
        static let rightClickText = "rightClickText"
        static let dragToIcon = "dragToIcon"
        static let showGhostMarker = "ghostMarker"
        static let launchAtLogin = "launchAtLogin"
        static let version = "prefsVersion"
    }

    private static let table: [(key: String, def: Bool)] = [
        (Keys.enabled, true),
        (Keys.finderCut, true),
        (Keys.textCut, true),
        (Keys.autoPaste, true),
        (Keys.showHUD, true),
        (Keys.rightClickFinder, true),
        (Keys.rightClickText, true),
        (Keys.dragToIcon, true),
        (Keys.showGhostMarker, true),
        (Keys.launchAtLogin, false)
    ]

    /// 必须先注册默认值，否则 bool 读出来全是 false
    static func bootstrap() {
        registerDefaults()
    }

    private static func bool(_ key: String, _ fallback: Bool) -> Bool {
        let def = table.first(where: { $0.key == key })?.def ?? fallback
        if d.object(forKey: key) == nil { return def }
        return d.bool(forKey: key)
    }

    static var enabled: Bool { bool(Keys.enabled, true) }
    static var finderCut: Bool { bool(Keys.finderCut, true) }
    static var textCut: Bool { bool(Keys.textCut, true) }
    static var autoPaste: Bool { bool(Keys.autoPaste, true) }
    static var showHUD: Bool { bool(Keys.showHUD, true) }
    static var rightClickFinder: Bool { bool(Keys.rightClickFinder, true) }
    static var rightClickText: Bool { bool(Keys.rightClickText, true) }
    static var dragToIcon: Bool { bool(Keys.dragToIcon, true) }
    static var showGhostMarker: Bool { bool(Keys.showGhostMarker, true) }
    static var launchAtLogin: Bool { bool(Keys.launchAtLogin, false) }
}
