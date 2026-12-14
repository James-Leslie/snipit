import AppKit
import ServiceManagement

@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var shortcuts: Shortcuts!
    /// The menu bar icon's item for each capture.
    private var captureItems: [(kind: CaptureKind, item: NSMenuItem)] = []
    private let recents = RecentsStore()

    private let recentsMenu = NSMenu()
    private var editors: [EditorWindowController] = []
    private var settings: SettingsWindowController?
    /// True from the moment a capture starts until its snip is in an editor or it's cancelled.
    private var isCapturing = false

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // One SnipIt is enough: a second copy would add a second menu bar icon and fight over
        // the hotkey.
        if let bundleID = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
               .contains(where: { $0 != .current }) {
            NSLog("SnipIt is already running; quitting this copy")
            NSApp.terminate(nil)
            return
        }

        shortcuts = Shortcuts { [weak self] kind in self?.capture(kind, afterMenu: false) }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = StatusIcon.make()
        statusItem.menu = makeStatusMenu()
        NSApp.mainMenu = makeMainMenu()

        enableStartAtLoginOnFirstRun()
        if !ScreenCapture.hasPermission {
            // Ask as soon as SnipIt first runs, rather than in the middle of the first snip.
            // macOS only ever shows its prompt once, so later launches do nothing here.
            ScreenCapture.requestPermission()
        }

        // `SnipIt --open image.png` opens a file straight in the editor (handy when developing).
        let arguments = CommandLine.arguments
        if let flag = arguments.firstIndex(of: "--open"), arguments.indices.contains(flag + 1),
           let snip = Snip(contentsOf: URL(fileURLWithPath: arguments[flag + 1])) {
            openEditor(for: snip)
        }

        // The shortcuts are off until the user turns them on, so the first launch opens
        // Settings to offer them. `SnipIt --settings` opens it too.
        let isFirstRun = !shortcuts.isAnyEnabled && !UserDefaults.standard.bool(forKey: "DidOfferShortcuts")
        if isFirstRun || arguments.contains("--settings") {
            UserDefaults.standard.set(true, forKey: "DidOfferShortcuts")
            showSettings(nil)
        }
    }

    // MARK: Menus

    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        for kind in CaptureKind.allCases {
            let item = item(kind.title, symbol: kind.symbol, action: #selector(captureFromMenu(_:)))
            captureItems.append((kind, item))
            menu.addItem(item)
        }

        menu.addItem(.separator())
        let recent = item("Recent Snips", symbol: "clock.arrow.circlepath", action: nil)
        recentsMenu.delegate = self
        recent.submenu = recentsMenu
        menu.addItem(recent)

        menu.addItem(.separator())
        let settings = item("Settings…", symbol: nil, action: #selector(showSettings(_:)))
        settings.keyEquivalent = ","
        menu.addItem(settings)
        let quit = item("Quit SnipIt", symbol: nil, action: #selector(quit))
        quit.keyEquivalent = "q"
        menu.addItem(quit)
        return menu
    }

    /// Called just before either menu appears. The recent snips are only read from disk when
    /// that submenu is actually opened.
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === recentsMenu {
            fillRecentsMenu()
            return
        }
        for (kind, item) in captureItems {
            let combo = shortcuts.activeCombo(for: kind)
            item.keyEquivalent = combo?.menuKeyEquivalent ?? ""
            item.keyEquivalentModifierMask = combo?.menuModifierMask ?? []
        }
    }

    private func fillRecentsMenu() {
        recentsMenu.removeAllItems()
        let entries = recents.entries()
        guard !entries.isEmpty else {
            let empty = NSMenuItem(title: "No Recent Snips", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            recentsMenu.addItem(empty)
            return
        }

        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true

        for entry in entries {
            let item = NSMenuItem(title: formatter.string(from: entry.date), action: #selector(openRecent(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = entry.id
            if let preview = recents.preview(for: entry) {
                item.subtitle = "\(Int(preview.pixelSize.width)) × \(Int(preview.pixelSize.height))"
                item.image = Self.menuThumbnail(preview.thumbnail)
            }
            recentsMenu.addItem(item)
        }
        recentsMenu.addItem(.separator())
        recentsMenu.addItem(item("Clear Recent Snips", symbol: nil, action: #selector(clearRecents)))
    }

    /// Centres a preview in a fixed box with rounded corners, so the menu's titles line up.
    private static func menuThumbnail(_ thumbnail: NSImage) -> NSImage {
        let box = CGSize(width: 64, height: 40)
        return NSImage(size: box, flipped: false) { _ in
            let fit = min(box.width / thumbnail.size.width, box.height / thumbnail.size.height, 1)
            let size = CGSize(width: thumbnail.size.width * fit, height: thumbnail.size.height * fit)
            let rect = CGRect(
                x: (box.width - size.width) / 2, y: (box.height - size.height) / 2,
                width: size.width, height: size.height)
            let clip = NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3)
            NSGraphicsContext.saveGraphicsState()
            clip.addClip()
            thumbnail.draw(in: rect)
            NSGraphicsContext.restoreGraphicsState()
            NSColor.labelColor.withAlphaComponent(0.18).setStroke()
            clip.lineWidth = 0.5
            clip.stroke()
            return true
        }
    }

    private func item(_ title: String, symbol: String?, action: Selector?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        if let symbol {
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        return item
    }

    /// The menu bar shown while a SnipIt window is open and SnipIt is in front. It is also what
    /// gives the editor its ⌘ shortcuts: the items reach the frontmost editor through the
    /// responder chain.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            holder.submenu = menu
            main.addItem(holder)
        }
        func command(_ title: String, _ action: Selector, _ key: String, shift: Bool = false) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            if shift { item.keyEquivalentModifierMask = [.command, .shift] }
            return item
        }
        // ⌘W in a window that isn't a snip. It sits unseen behind Copy and Close, which takes
        // the key whenever a snip is in front.
        let close = command("Close Window", #selector(NSWindow.performClose(_:)), "w")
        close.isHidden = true
        close.allowsKeyEquivalentWhenHidden = true

        add("SnipIt", [
            command("Settings…", #selector(showSettings(_:)), ","),
            .separator(),
            command("Hide SnipIt", #selector(NSApplication.hide(_:)), "h"),
            .separator(),
            command("Quit SnipIt", #selector(quitOrCloseWindow(_:)), "q"),
        ])
        add("File", [
            command("Save to Downloads", #selector(EditorWindowController.saveToDownloads(_:)), "s"),
            command("Copy and Close", #selector(EditorWindowController.finish(_:)), "w"),
            close,
        ])
        add("Edit", [
            command("Undo", #selector(EditorWindowController.undoAnnotation(_:)), "z"),
            command("Redo", #selector(EditorWindowController.redoAnnotation(_:)), "z", shift: true),
            .separator(),
            command("Copy", #selector(EditorWindowController.copyImage(_:)), "c"),
        ])
        return main
    }

    // MARK: Capturing

    @objc private func captureFromMenu(_ sender: NSMenuItem) {
        guard let kind = captureItems.first(where: { $0.item === sender })?.kind else { return }
        capture(kind, afterMenu: true)
    }

    /// `afterMenu` is true when the capture was chosen from the menu bar icon's menu, which
    /// has to finish fading out before the screen is photographed.
    private func capture(_ kind: CaptureKind, afterMenu: Bool) {
        switch kind {
        case .area: snipArea(afterMenu: afterMenu)
        case .window: captureWindow(afterMenu: afterMenu)
        case .fullScreen: captureFullScreen(afterMenu: afterMenu)
        }
    }

    /// Freezes the screen and lets the user drag out a region.
    private func snipArea(afterMenu: Bool) {
        capture(afterMenu: afterMenu) {
            let shots = try await ScreenCapture.captureAllScreens()
            return await SelectionOverlay(shots: shots).select()
        }
    }

    /// Captures the front window on its own.
    private func captureWindow(afterMenu: Bool) {
        capture(afterMenu: afterMenu) {
            let captured = try await ScreenCapture.captureFrontWindow()
            if captured == nil { NSSound.beep() }
            return captured
        }
    }

    /// Captures the whole of the display the pointer is on.
    private func captureFullScreen(afterMenu: Bool) {
        capture(afterMenu: afterMenu) {
            let shot = try await ScreenCapture.captureScreenUnderPointer()
            return Capture(snip: Snip(image: shot.image, scale: shot.scale), screenRect: shot.screen.frame)
        }
    }

    /// Runs one capture at a time, opens the result in an editor, and explains failures.
    /// `take` returns nil if the user cancelled.
    private func capture(afterMenu: Bool, _ take: @escaping () async throws -> Capture?) {
        guard !isCapturing else { return }
        isCapturing = true
        Task {
            do {
                if afterMenu {
                    // The menu takes a moment to fade; capturing sooner would photograph it.
                    try? await Task.sleep(for: .milliseconds(300))
                }
                let captured = try await take()
                isCapturing = false
                guard let captured else {
                    updatePresence()
                    return
                }
                openEditor(for: captured.snip, sourceRect: captured.screenRect)
                // Stored on the next turn of the run loop, so the editor is on screen before
                // the image is encoded (which takes a moment for a whole display).
                DispatchQueue.main.async { [recents] in recents.save(captured.snip) }
            } catch {
                isCapturing = false
                if case ScreenCapture.Failure.permissionDenied = error {
                    explainScreenRecordingPermission()
                } else {
                    NSLog("SnipIt: capture failed: \(error.localizedDescription)")
                    showAlert(title: "SnipIt couldn’t capture the screen", message: error.localizedDescription)
                }
            }
        }
    }

    // MARK: Editing

    private func openEditor(for snip: Snip, sourceRect: CGRect? = nil) {
        let editor = EditorWindowController(snip: snip, sourceRect: sourceRect) { [weak self] editor, result, png in
            guard let self else { return }
            recents.save(result, png: png)
            editors.removeAll { $0 === editor }
            updatePresence()
        }
        editors.append(editor)
        updatePresence()
        editor.show()
    }

    /// SnipIt's place on screen follows from what it is showing. With a window open it behaves
    /// like an ordinary app, in ⌘-Tab and the Dock, so the window can be found again (macOS
    /// ties those two together). With nothing open it lives only in the menu bar and hands
    /// focus back, so ⌘V lands in the app the user was working in.
    private func updatePresence() {
        let hasWindow = !editors.isEmpty || settings?.isOpen == true
        let hadWindow = NSApp.activationPolicy() == .regular
        NSApp.setActivationPolicy(hasWindow ? .regular : .accessory)
        if hasWindow, !hadWindow {
            wakeMenuBar()
        } else if !hasWindow, !isCapturing {
            NSApp.hide(nil)
        }
    }

    /// When an app turns from menu-bar-only into an ordinary one, macOS draws its menus in
    /// the menu bar but ignores clicks on them until the app is next brought to the front.
    /// So step aside to a system process that shows nothing and come straight back. (Not to
    /// the Dock: one set to hide slides into view when it is brought to the front.)
    private func wakeMenuBar() {
        let bystanders = ["com.apple.systemuiserver", "com.apple.loginwindow"]
        guard let bystander = bystanders.lazy
            .compactMap({ NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }).first
        else { return }
        // On the next turn of the run loop, once the window that prompted this is on screen.
        DispatchQueue.main.async {
            bystander.activate()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                // Unless the window has already gone, in which case focus belongs elsewhere.
                guard NSApp.activationPolicy() == .regular else { return }
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    @objc func showSettings(_ sender: Any?) {
        let settings = settings ?? SettingsWindowController(shortcuts: shortcuts) { [weak self] in self?.updatePresence() }
        self.settings = settings
        settings.show()
        updatePresence()
    }

    @objc private func openRecent(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        if let open = editors.first(where: { $0.snipID == id }) {
            open.show()
            return
        }
        guard let entry = recents.entries().first(where: { $0.id == id }), let snip = recents.load(entry) else { return }
        openEditor(for: snip)
    }

    @objc private func clearRecents() {
        recents.clear()
    }

    // MARK: Permissions and login

    private func explainScreenRecordingPermission() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "SnipIt needs permission to record the screen"
        alert.informativeText = "Turn on SnipIt under Privacy & Security → Screen & System Audio Recording, then quit and reopen SnipIt."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Not Now")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// SnipIt is meant to start at login, so it registers itself the first time it runs from
    /// an Applications folder. After that, the menu item is the only thing that changes it.
    private func enableStartAtLoginOnFirstRun() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "DidSetUpStartAtLogin"),
              Bundle.main.bundlePath.contains("/Applications/")
        else { return }
        defaults.set(true, forKey: "DidSetUpStartAtLogin")
        do {
            try SMAppService.mainApp.register()
        } catch {
            NSLog("SnipIt: couldn't enable Start at Login: \(error.localizedDescription)")
        }
    }

    private func showAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }

    // MARK: Quitting

    /// Quit chosen from the menu bar icon: unambiguous, so no questions asked.
    @objc private func quit() {
        NSApp.terminate(nil)
    }

    /// ⌘Q with a window open. Quitting takes the shortcuts away with it, which is rarely
    /// what's wanted when the aim was to get rid of the window, so ask which was meant.
    /// The answer can be remembered; Settings shows it and can change it.
    @objc func quitOrCloseWindow(_ sender: Any?) {
        let settingsWindow = settings?.window?.isKeyWindow == true ? settings?.window : nil
        let editor = settingsWindow == nil ? editors.first(where: { $0.window?.isKeyWindow == true }) ?? editors.last : nil
        guard settingsWindow != nil || editor != nil else {
            NSApp.terminate(nil)
            return
        }

        let defaults = UserDefaults.standard
        var choice = defaults.string(forKey: "QuitChoice")
        if choice != "quit", choice != "close" {
            let alert = NSAlert()
            alert.messageText = "Quit SnipIt, or just close this \(editor == nil ? "window" : "snip")?"
            alert.informativeText =
                "If you quit, SnipIt’s shortcuts stop working until you open it again. If you close the window, "
                + (editor == nil ? "" : "the snip is copied and ") + "SnipIt stays in the menu bar."
            alert.addButton(withTitle: "Close Window")
            let quitButton = alert.addButton(withTitle: "Quit")
            // A second ⌘Q means it.
            quitButton.keyEquivalent = "q"
            quitButton.keyEquivalentModifierMask = .command
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "Remember my choice"

            choice = alert.runModal() == .alertFirstButtonReturn ? "close" : "quit"
            if alert.suppressionButton?.state == .on {
                defaults.set(choice, forKey: "QuitChoice")
            }
        }

        if choice == "quit" {
            NSApp.terminate(nil)
        } else if let editor {
            editor.finish()
        } else {
            settingsWindow?.close()
        }
    }
}
