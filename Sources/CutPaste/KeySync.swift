import Cocoa

/// 带标记的事件合成：所有我们发出的按键都打上 userData 标记，
/// 这样键盘监听里能一眼认出「这是我自己发的」，不会形成回环。
enum KeySync {
    static let source: CGEventSource? = {
        let s = CGEventSource(stateID: .privateState)
        s?.setLocalEventsFilterDuringSuppressionState([], state: .eventSuppressionStateSuppressionInterval)
        return s
    }()

    /// 任意常量都行，只要是只有我们会用的值
    static let syntheticTag: Int64 = 0x43757450_73796E63 // "CutPsync"

    static func modifiers(extra: CGEventFlags = []) -> CGEventFlags {
        let current = CGEventSource.flagsState(.combinedSessionState)
        let relevant: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl, .maskAlphaShift]
        return current.intersection(relevant).union(extra)
    }

    static func post(_ key: CGKeyCode, down: Bool, flags f: CGEventFlags) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { return }
        event.flags = f
        event.setIntegerValueField(.eventSourceUserData, value: syntheticTag)
        event.post(tap: .cghidEventTap)
    }

    static func chord(_ key: CGKeyCode, extra: CGEventFlags = []) {
        let f = modifiers(extra: extra)
        post(key, down: true, flags: f)
        usleep(6_000)
        post(key, down: false, flags: f)
    }

    static func typeCharacter(_ s: String, flags: CGEventFlags = []) {
        for scalar in s.unicodeScalars {
            var ch = UniChar(scalar.value)
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
                event.flags = flags
                event.keyboardSetUnicodeString(stringLength: 1, unicodeString: &ch)
                event.setIntegerValueField(.eventSourceUserData, value: syntheticTag)
                event.post(tap: .cghidEventTap)
                usleep(3_000)
            }
        }
    }
}
