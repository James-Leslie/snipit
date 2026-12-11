import AppKit
import Carbon.HIToolbox

/// A global keyboard shortcut, e.g. "cmd+shift+s".
struct KeyCombo {
    let keyCode: UInt32
    let carbonModifiers: UInt32
    /// The key and modifiers as AppKit wants them, for showing the shortcut beside a menu item.
    let menuKeyEquivalent: String
    let menuModifierMask: NSEvent.ModifierFlags
    /// The shortcut as macOS writes it, e.g. "⇧⌘S".
    let display: String

    /// Snip's shortcut: ⌘⇧S.
    static let standard = KeyCombo(string: "cmd+shift+s")!

    /// The shortcut in use: the `HotKey` default if set and valid, otherwise ⌘⇧S.
    /// To try another without rebuilding: `defaults write com.jamesleslie.Snip HotKey "ctrl+shift+s"`.
    static var current: KeyCombo {
        UserDefaults.standard.string(forKey: "HotKey").flatMap(KeyCombo.init(string:)) ?? standard
    }

    init?(string: String) {
        let parts = string.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let key = parts.last, let code = Self.keyCodes[key] else { return nil }

        // In the order macOS displays them: ⌃⌥⇧⌘.
        let known: [(names: Set<String>, carbon: Int, flag: NSEvent.ModifierFlags, symbol: String)] = [
            (["ctrl", "control"], controlKey, .control, "⌃"),
            (["opt", "option", "alt"], optionKey, .option, "⌥"),
            (["shift"], shiftKey, .shift, "⇧"),
            (["cmd", "command"], cmdKey, .command, "⌘"),
        ]
        let requested = Set(parts.dropLast())
        guard !requested.isEmpty,
              requested.allSatisfy({ name in known.contains { $0.names.contains(name) } })
        else { return nil }

        var carbon = 0
        var flags: NSEvent.ModifierFlags = []
        var symbols = ""
        for modifier in known where !requested.isDisjoint(with: modifier.names) {
            carbon |= modifier.carbon
            flags.insert(modifier.flag)
            symbols += modifier.symbol
        }

        keyCode = code
        carbonModifiers = UInt32(carbon)
        menuKeyEquivalent = key
        menuModifierMask = flags
        display = symbols + key.uppercased()
    }

    private static let keyCodes: [String: UInt32] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32,
        "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
        "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29,
    ]
}

/// Registers one system-wide hotkey for as long as the app runs. Uses the Carbon hotkey
/// API, which needs no Accessibility or Input Monitoring permission.
final class HotKey {
    private let action: () -> Void

    /// Returns nil if the shortcut is already taken by another app.
    init?(combo: KeyCombo, action: @escaping () -> Void) {
        self.action = action

        var handler: EventHandlerRef?
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return noErr }
                // Carbon delivers hotkey events on the main thread.
                MainActor.assumeIsolated {
                    Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue().action()
                }
                return noErr
            },
            1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard installed == noErr else { return nil }

        var hotKey: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x534E_4950) /* 'SNIP' */, id: 1)
        let registered = RegisterEventHotKey(
            combo.keyCode, combo.carbonModifiers, id, GetApplicationEventTarget(), 0, &hotKey)
        guard registered == noErr else {
            RemoveEventHandler(handler)
            return nil
        }
    }
}
