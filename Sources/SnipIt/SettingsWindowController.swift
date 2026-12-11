import AppKit
import Carbon.HIToolbox
import ServiceManagement

/// SnipIt's settings: the shortcut for each capture, starting at login, and what ⌘Q does.
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let shortcuts: Shortcuts
    private let onClose: () -> Void

    /// Each capture's controls: its shortcut, the button that puts the suggested shortcut
    /// back, and the switch that turns the shortcut on.
    private var rows: [(kind: CaptureKind, recorder: ShortcutRecorder, reset: NSButton, toggle: NSSwitch)] = []
    /// Under the shortcuts; says what is wrong with one, and is otherwise empty.
    private let note = NSTextField(labelWithString: "")
    private let startAtLogin = NSButton(checkboxWithTitle: "Start SnipIt at login", target: nil, action: nil)
    private let quitChoice = NSPopUpButton()
    private(set) var isOpen = false

    /// The `QuitChoice` default for each row of the ⌘Q menu, in order.
    private static let quitChoices: [(title: String, value: String?)] = [
        ("Ask what to do", nil), ("Close the window", "close"), ("Quit SnipIt", "quit"),
    ]

    init(shortcuts: Shortcuts, onClose: @escaping () -> Void) {
        self.shortcuts = shortcuts
        self.onClose = onClose
        let window = SettingsWindow(
            contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "SnipIt Settings"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self

        let content = makeContent()
        window.contentView = content
        window.setContentSize(content.fittingSize)
        window.recalculateKeyViewLoop()
        window.initialFirstResponder = rows.first?.recorder
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show() {
        refresh()
        if !isOpen { window?.center() }
        isOpen = true
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: Building

    private func makeContent() -> NSView {
        // Columns: the capture, its shortcut, Reset, the on/off switch.
        let grid = NSGridView(numberOfColumns: 4, rows: 0)
        grid.rowSpacing = 10
        grid.columnSpacing = 8
        grid.yPlacement = .center
        grid.column(at: 0).width = 180
        grid.column(at: 2).trailingPadding = 10

        for kind in CaptureKind.allCases {
            let icon = NSImageView(image: NSImage(systemSymbolName: kind.symbol, accessibilityDescription: nil) ?? NSImage())
            icon.contentTintColor = .secondaryLabelColor
            icon.widthAnchor.constraint(equalToConstant: 20).isActive = true
            let title = NSStackView(views: [icon, NSTextField(labelWithString: kind.title)])
            title.spacing = 8

            let recorder = ShortcutRecorder()
            recorder.onChange = { [weak self] combo in self?.change(kind, to: combo) { $0.set(combo, for: kind) } }
            recorder.onRecordingChange = { [shortcuts] isRecording in shortcuts.isSuspended = isRecording }
            recorder.setAccessibilityTitle("Shortcut for \(kind.title)")

            let reset = NSButton(title: "Reset", target: self, action: #selector(resetShortcut(_:)))
            reset.controlSize = .small

            let toggle = NSSwitch()
            toggle.controlSize = .small
            toggle.target = self
            toggle.action = #selector(toggleShortcut(_:))
            toggle.setAccessibilityLabel("Shortcut for \(kind.title)")

            rows.append((kind, recorder, reset, toggle))
            grid.addRow(with: [title, recorder, reset, toggle])
        }

        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .systemRed
        note.lineBreakMode = .byTruncatingTail

        startAtLogin.target = self
        startAtLogin.action = #selector(toggleStartAtLogin)

        Self.quitChoices.forEach { quitChoice.addItem(withTitle: $0.title) }
        quitChoice.target = self
        quitChoice.action = #selector(chooseQuit)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let quitRow = NSStackView(views: [NSTextField(labelWithString: "⌘Q with a SnipIt window open"), spacer, quitChoice])

        let divider = NSBox()
        divider.boxType = .separator

        let stack = NSStackView(views: [
            heading("Shortcuts"), grid, note, divider, heading("General"), startAtLogin, quitRow,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.setCustomSpacing(6, after: grid)
        stack.setCustomSpacing(16, after: divider)
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 22, bottom: 22, right: 22)
        // Everything is as wide as the grid of shortcuts.
        let width = grid.fittingSize.width
        for view in stack.arrangedSubviews {
            view.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        return stack
    }

    private func heading(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        return label
    }

    // MARK: Changes

    /// Makes one change to a capture's shortcut, and says so if it was refused.
    private func change(_ kind: CaptureKind, to combo: KeyCombo? = nil, _ change: (Shortcuts) -> Bool) {
        if change(shortcuts) {
            refresh()
        } else {
            NSSound.beep()
            refresh(saying: inUse([combo ?? shortcuts.combo(for: kind)]))
        }
    }

    @objc private func toggleShortcut(_ sender: NSSwitch) {
        guard let kind = rows.first(where: { $0.toggle === sender })?.kind else { return }
        change(kind) { $0.setEnabled(sender.state == .on, for: kind) }
    }

    @objc private func resetShortcut(_ sender: NSButton) {
        guard let kind = rows.first(where: { $0.reset === sender })?.kind else { return }
        change(kind, to: kind.suggestedShortcut) { $0.set(kind.suggestedShortcut, for: kind) }
    }

    @objc private func toggleStartAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
            refresh()
        } catch {
            refresh()
            let alert = NSAlert()
            alert.messageText = "Couldn’t change Start at login"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    @objc private func chooseQuit() {
        UserDefaults.standard.set(Self.quitChoices[quitChoice.indexOfSelectedItem].value, forKey: "QuitChoice")
    }

    private func inUse(_ combos: [KeyCombo]) -> String? {
        guard !combos.isEmpty else { return nil }
        return "\(combos.map(\.display).formatted(.list(type: .and))) \(combos.count == 1 ? "is" : "are") already in use."
    }

    /// Shows the settings as they now stand. The note is `problem`, about a change that was
    /// just refused, or else names any shortcut that is on but that something else has taken.
    private func refresh(saying problem: String? = nil) {
        for (kind, recorder, reset, toggle) in rows {
            let isOn = shortcuts.isEnabled(kind)
            recorder.combo = shortcuts.combo(for: kind)
            recorder.isEnabled = isOn
            reset.isEnabled = isOn && shortcuts.combo(for: kind) != kind.suggestedShortcut
            toggle.state = isOn ? .on : .off
        }
        note.stringValue = problem ?? inUse(shortcuts.blocked.map(shortcuts.combo(for:))) ?? ""
        startAtLogin.state = SMAppService.mainApp.status == .enabled ? .on : .off
        let stored = UserDefaults.standard.string(forKey: "QuitChoice")
        quitChoice.selectItem(at: Self.quitChoices.firstIndex { $0.value == stored } ?? 0)
    }

    // MARK: Window

    func windowDidResignKey(_ notification: Notification) {
        rows.forEach { $0.recorder.stopRecording() }
    }

    func windowWillClose(_ notification: Notification) {
        rows.forEach { $0.recorder.stopRecording() }
        isOpen = false
        onClose()
    }
}

/// Esc closes the settings, as it closes a snip.
private final class SettingsWindow: NSWindow {
    override func keyDown(with event: NSEvent) {
        if Int(event.keyCode) == kVK_Escape {
            performClose(nil)
        } else {
            super.keyDown(with: event)
        }
    }
}

/// Shows one shortcut and records a new one: click it (or press Space), then press the keys.
/// Esc cancels.
final class ShortcutRecorder: NSView {
    var combo: KeyCombo? { didSet { update() } }
    /// Dimmed, and deaf to clicks and keys, while its shortcut is turned off.
    var isEnabled = true { didSet { if !isEnabled { stopRecording() }; update() } }
    var onChange: (KeyCombo) -> Void = { _ in }
    var onRecordingChange: (Bool) -> Void = { _ in }

    private let label = NSTextField(labelWithString: "")
    /// Watches the keyboard while recording; nil the rest of the time.
    private var monitor: Any?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous

        label.alignment = .center
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        addSubview(label)

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        update()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: 120, height: 26) }

    override func layout() {
        super.layout()
        let height = label.intrinsicContentSize.height
        label.frame = CGRect(x: 6, y: ((bounds.height - height) / 2).rounded(), width: bounds.width - 12, height: height)
    }

    private func update() {
        let isRecording = monitor != nil
        label.stringValue = isRecording ? "Press keys…" : combo?.display ?? ""
        label.textColor = isRecording ? .secondaryLabelColor : .labelColor
        alphaValue = isEnabled ? 1 : 0.4
        setAccessibilityLabel(label.stringValue)
        setAccessibilityEnabled(isEnabled)
        needsDisplay = true
    }

    // Colours are set here so they follow light and dark mode.
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let isRecording = monitor != nil
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        layer?.borderWidth = isRecording ? 2 : 1
        layer?.borderColor = (isRecording ? NSColor.controlAccentColor : NSColor.labelColor.withAlphaComponent(0.12)).cgColor
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
    }

    // MARK: Input

    override var acceptsFirstResponder: Bool { isEnabled }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return true
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        window?.makeFirstResponder(self)
        if monitor == nil {
            startRecording()
        } else {
            stopRecording()
        }
    }

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case kVK_Space, kVK_Return: startRecording()
        default: super.keyDown(with: event)
        }
    }

    private func startRecording() {
        guard monitor == nil else { return }
        onRecordingChange(true)
        // Every key press in this window comes here first, ⌘ shortcuts included, so that
        // ⌘S can be recorded instead of saving something.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === window else { return event }
            record(event)
            return nil
        }
        update()
    }

    func stopRecording() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        onRecordingChange(false)
        update()
    }

    private func record(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.control, .option, .shift, .command])
        if modifiers.isEmpty, Int(event.keyCode) == kVK_Escape {
            stopRecording()
            return
        }
        guard let combo = KeyCombo(keyCode: UInt32(event.keyCode), modifiers: modifiers) else {
            // Not something that can be a shortcut (no ⌃, ⌥ or ⌘, or an unsupported key).
            NSSound.beep()
            return
        }
        stopRecording()
        onChange(combo)
    }
}
