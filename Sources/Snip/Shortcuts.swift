import AppKit

/// The three ways to capture. Each has a global shortcut that can be turned on in Settings.
enum CaptureKind: CaseIterable {
    case area, window, fullScreen

    var title: String {
        switch self {
        case .area: "Snip Area"
        case .window: "Capture Window"
        case .fullScreen: "Capture Full Screen"
        }
    }

    var symbol: String {
        switch self {
        case .area: "rectangle.dashed"
        case .window: "macwindow"
        case .fullScreen: "display"
        }
    }

    /// Where a shortcut other than the suggested one is kept in the defaults. Whether the
    /// shortcut is on is kept under the same name with "Enabled" added.
    var defaultsKey: String {
        switch self {
        case .area: "HotKey"
        case .window: "WindowHotKey"
        case .fullScreen: "FullScreenHotKey"
        }
    }

    /// The capture's shortcut until the user records another.
    var suggestedShortcut: KeyCombo {
        switch self {
        case .area: KeyCombo(string: "cmd+shift+s")!
        case .window: KeyCombo(string: "cmd+shift+w")!
        case .fullScreen: KeyCombo(string: "cmd+shift+a")!
        }
    }
}

/// The global shortcut for each capture, kept registered with the system while it is turned
/// on. All are off until the user turns them on. Each starts out as the suggested shortcut
/// and can be changed to any other.
final class Shortcuts {
    private let onPress: (CaptureKind) -> Void
    private var combos: [CaptureKind: KeyCombo] = [:]
    private var enabled: Set<CaptureKind> = []
    private var hotKeys: [CaptureKind: HotKey] = [:]

    init(onPress: @escaping (CaptureKind) -> Void) {
        self.onPress = onPress
        let defaults = UserDefaults.standard
        for kind in CaptureKind.allCases {
            combos[kind] = defaults.string(forKey: kind.defaultsKey).flatMap(KeyCombo.init(string:))
            if defaults.bool(forKey: kind.defaultsKey + "Enabled") { enabled.insert(kind) }
            register(kind)
        }
    }

    var isAnyEnabled: Bool { !enabled.isEmpty }

    func isEnabled(_ kind: CaptureKind) -> Bool { enabled.contains(kind) }

    /// The capture's shortcut, whether or not it is turned on.
    func combo(for kind: CaptureKind) -> KeyCombo { combos[kind] ?? kind.suggestedShortcut }

    /// The capture's shortcut if pressing it right now would work.
    func activeCombo(for kind: CaptureKind) -> KeyCombo? {
        hotKeys[kind] == nil ? nil : combo(for: kind)
    }

    /// Captures whose shortcut is turned on but which the system wouldn't register, because
    /// something else already holds it.
    var blocked: [CaptureKind] {
        isSuspended ? [] : CaptureKind.allCases.filter { enabled.contains($0) && hotKeys[$0] == nil }
    }

    /// Off while Settings is recording a new shortcut, so that pressing one already in use
    /// records it rather than taking a snip.
    var isSuspended = false {
        didSet {
            hotKeys = [:]
            if !isSuspended { CaptureKind.allCases.forEach(register) }
        }
    }

    /// Both return false and change nothing if another capture's live shortcut is the same,
    /// or the system won't register it.
    @discardableResult
    func setEnabled(_ isEnabled: Bool, for kind: CaptureKind) -> Bool {
        update(kind, combo: combo(for: kind), isEnabled: isEnabled)
    }

    @discardableResult
    func set(_ combo: KeyCombo, for kind: CaptureKind) -> Bool {
        update(kind, combo: combo, isEnabled: isEnabled(kind))
    }

    private func update(_ kind: CaptureKind, combo: KeyCombo, isEnabled: Bool) -> Bool {
        if isEnabled {
            guard !enabled.contains(where: { $0 != kind && self.combo(for: $0) == combo }) else { return false }
            // Let go of this capture's current hotkey first: it may be the very same shortcut.
            hotKeys[kind] = nil
            guard let hotKey = hotKey(for: kind, combo: combo) else {
                register(kind)
                return false
            }
            hotKeys[kind] = isSuspended ? nil : hotKey
            enabled.insert(kind)
        } else {
            hotKeys[kind] = nil
            enabled.remove(kind)
        }
        combos[kind] = combo

        // Only a shortcut that differs from the suggested one is written down.
        let defaults = UserDefaults.standard
        defaults.set(combo == kind.suggestedShortcut ? nil : combo.string, forKey: kind.defaultsKey)
        defaults.set(isEnabled, forKey: kind.defaultsKey + "Enabled")
        return true
    }

    private func register(_ kind: CaptureKind) {
        hotKeys[kind] = enabled.contains(kind) && !isSuspended ? hotKey(for: kind, combo: combo(for: kind)) : nil
    }

    private func hotKey(for kind: CaptureKind, combo: KeyCombo) -> HotKey? {
        HotKey(combo: combo) { [onPress] in onPress(kind) }
    }
}
