import AppKit
import Carbon.HIToolbox

/// A keyboard shortcut: one key with some of ⌃⌥⇧⌘. Written as text, it looks like
/// "cmd+shift+s", which is how it is kept in the defaults.
struct KeyCombo: Equatable {
    let keyCode: UInt32
    let modifiers: NSEvent.ModifierFlags
    /// The key's name: "s", "7", "f5", "space".
    private let key: String

    /// Nil for a key SnipIt doesn't offer, or without ⌃, ⌥ or ⌘ held: a plain or shifted key
    /// as a system-wide shortcut would swallow ordinary typing.
    init?(keyCode: UInt32, modifiers: NSEvent.ModifierFlags) {
        let modifiers = modifiers.intersection([.control, .option, .shift, .command])
        guard let key = Self.keys.first(where: { $0.code == keyCode })?.name,
              !modifiers.isDisjoint(with: [.control, .option, .command])
        else { return nil }
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    init?(string: String) {
        let parts = string.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let name = parts.last, let code = Self.keys.first(where: { $0.name == name })?.code else { return nil }
        var modifiers: NSEvent.ModifierFlags = []
        for part in parts.dropLast() {
            guard let modifier = Self.modifierKeys.first(where: { $0.names.contains(part) }) else { return nil }
            modifiers.insert(modifier.flag)
        }
        self.init(keyCode: code, modifiers: modifiers)
    }

    var string: String {
        (heldModifiers.map { $0.names[0] } + [key]).joined(separator: "+")
    }

    /// The shortcut as macOS writes it, e.g. "⇧⌘S".
    var display: String {
        heldModifiers.map(\.symbol).joined() + (key == "space" ? "Space" : key.uppercased())
    }

    var carbonModifiers: UInt32 {
        UInt32(heldModifiers.reduce(0) { $0 | $1.carbon })
    }

    /// The key as AppKit wants it, for showing the shortcut beside a menu item.
    var menuKeyEquivalent: String {
        if key == "space" { return " " }
        if key.count > 1, let number = Int(key.dropFirst()), let scalar = UnicodeScalar(NSF1FunctionKey + number - 1) {
            return String(Character(scalar))
        }
        return key
    }

    var menuModifierMask: NSEvent.ModifierFlags { modifiers }

    private var heldModifiers: [ModifierKey] {
        Self.modifierKeys.filter { modifiers.contains($0.flag) }
    }

    private typealias ModifierKey = (names: [String], flag: NSEvent.ModifierFlags, carbon: Int, symbol: String)

    /// In the order macOS displays them: ⌃⌥⇧⌘.
    private static let modifierKeys: [ModifierKey] = [
        (["ctrl", "control"], .control, controlKey, "⌃"),
        (["opt", "option", "alt"], .option, optionKey, "⌥"),
        (["shift"], .shift, shiftKey, "⇧"),
        (["cmd", "command"], .command, cmdKey, "⌘"),
    ]

    private static let keys: [(name: String, code: UInt32)] = [
        ("a", 0), ("s", 1), ("d", 2), ("f", 3), ("h", 4), ("g", 5), ("z", 6), ("x", 7), ("c", 8), ("v", 9),
        ("b", 11), ("q", 12), ("w", 13), ("e", 14), ("r", 15), ("y", 16), ("t", 17), ("o", 31), ("u", 32),
        ("i", 34), ("p", 35), ("l", 37), ("j", 38), ("k", 40), ("n", 45), ("m", 46),
        ("1", 18), ("2", 19), ("3", 20), ("4", 21), ("5", 23), ("6", 22), ("7", 26), ("8", 28), ("9", 25), ("0", 29),
        ("f1", 122), ("f2", 120), ("f3", 99), ("f4", 118), ("f5", 96), ("f6", 97),
        ("f7", 98), ("f8", 100), ("f9", 101), ("f10", 109), ("f11", 103), ("f12", 111),
        ("space", 49),
    ]
}

/// One system-wide hotkey, registered for as long as this object lives. Uses the Carbon
/// hotkey API, which needs no Accessibility or Input Monitoring permission.
final class HotKey {
    private static var count: UInt32 = 0

    /// Tells this hotkey's presses apart from any other registered by the app.
    private let id: UInt32
    private let action: () -> Void
    private var handler: EventHandlerRef?
    private var registration: EventHotKeyRef?

    /// Returns nil if the system won't register the shortcut, which is what happens when
    /// something else already holds it.
    init?(combo: KeyCombo, action: @escaping () -> Void) {
        Self.count += 1
        id = Self.count
        self.action = action

        var handler: EventHandlerRef?
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var pressed = EventHotKeyID()
                GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &pressed)
                let pressedID = pressed.id
                // Carbon delivers hotkey events on the main thread.
                return MainActor.assumeIsolated {
                    let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
                    // Every hotkey's handler sees every press; pass on the ones that aren't ours.
                    guard hotKey.id == pressedID else { return OSStatus(eventNotHandledErr) }
                    hotKey.action()
                    return noErr
                }
            },
            1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard installed == noErr else { return nil }

        var registration: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x534E_4950) /* 'SNIP' */, id: id)
        let registered = RegisterEventHotKey(
            combo.keyCode, combo.carbonModifiers, hotKeyID, GetApplicationEventTarget(), 0, &registration)
        guard registered == noErr else {
            RemoveEventHandler(handler)
            return nil
        }
        self.handler = handler
        self.registration = registration
    }

    isolated deinit {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
    }
}
