import AppKit
import ServiceManagement

@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?
    private let combo = KeyCombo.current
    private let recents = RecentsStore()

    private let recentsMenu = NSMenu()
    private var startAtLoginItem: NSMenuItem!

    private var editors: [EditorWindowController] = []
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
        // One Snip is enough: a second copy would add a second menu bar icon and fight over
        // the hotkey.
        if let bundleID = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
               .contains(where: { $0 != .current }) {
            NSLog("Snip is already running; quitting this copy")
            NSApp.terminate(nil)
            return
        }

        hotKey = HotKey(combo: combo) { [weak self] in self?.snipArea(afterMenu: false) }
        if hotKey == nil {
            NSLog("Snip: couldn't register \(combo.display); another app is using it")
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = StatusIcon.make()
        statusItem.menu = makeStatusMenu()
        NSApp.mainMenu = makeMainMenu()

        enableStartAtLoginOnFirstRun()
        if !ScreenCapture.hasPermission {
            // Ask as soon as Snip first runs, rather than in the middle of the first snip.
            // macOS only ever shows its prompt once, so later launches do nothing here.
            ScreenCapture.requestPermission()
        }

        // `Snip --open image.png` opens a file straight in the editor (handy when developing).
        let arguments = CommandLine.arguments
        if let flag = arguments.firstIndex(of: "--open"), arguments.indices.contains(flag + 1),
           let snip = Snip(contentsOf: URL(fileURLWithPath: arguments[flag + 1])) {
            openEditor(for: snip)
        }
    }

    // MARK: Menus

    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        let area = item("Snip Area", symbol: "rectangle.dashed", action: #selector(snipAreaFromMenu))
        menu.addItem(area)
        menu.addItem(item("Capture Full Screen", symbol: "macwindow", action: #selector(captureFullScreen)))
        if hotKey != nil {
            area.keyEquivalent = combo.menuKeyEquivalent
            area.keyEquivalentModifierMask = combo.menuModifierMask
        } else {
            let note = NSMenuItem(title: "\(combo.display) is in use by another app", action: nil, keyEquivalent: "")
            note.isEnabled = false
            menu.addItem(note)
        }

        menu.addItem(.separator())
        let recent = item("Recent Snips", symbol: "clock.arrow.circlepath", action: nil)
        recentsMenu.delegate = self
        recent.submenu = recentsMenu
        menu.addItem(recent)

        menu.addItem(.separator())
        startAtLoginItem = item("Start at Login", symbol: nil, action: #selector(toggleStartAtLogin))
        menu.addItem(startAtLoginItem)
        let quit = item("Quit Snip", symbol: nil, action: #selector(quit))
        quit.keyEquivalent = "q"
        menu.addItem(quit)
        return menu
    }

    /// Called just before either menu appears. The recent snips are only read from disk when
    /// that submenu is actually opened.
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === recentsMenu {
            fillRecentsMenu()
        } else {
            startAtLoginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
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

    /// The menu bar shown while a snip window is open and Snip is in front. It is also what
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
        add("Snip", [
            command("Hide Snip", #selector(NSApplication.hide(_:)), "h"),
            .separator(),
            command("Quit Snip", #selector(quitOrCloseWindow(_:)), "q"),
        ])
        add("File", [
            command("Save to Downloads", #selector(EditorWindowController.saveToDownloads(_:)), "s"),
            command("Copy and Close", #selector(EditorWindowController.finish(_:)), "w"),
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

    @objc private func snipAreaFromMenu() { snipArea(afterMenu: true) }

    /// Freezes the screen and lets the user drag out a region.
    private func snipArea(afterMenu: Bool) {
        capture(afterMenu: afterMenu) {
            let shots = try await ScreenCapture.captureAllScreens()
            return await SelectionOverlay(shots: shots).select()
        }
    }

    @objc private func captureFullScreen() {
        capture(afterMenu: true) {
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
                    NSLog("Snip: capture failed: \(error.localizedDescription)")
                    showAlert(title: "Snip couldn’t capture the screen", message: error.localizedDescription)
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

    /// Snip's place on screen follows from what it is showing. With a snip open it behaves
    /// like an ordinary app, in ⌘-Tab and the Dock, so the window can be found again (macOS
    /// ties those two together). With nothing open it lives only in the menu bar and hands
    /// focus back, so ⌘V lands in the app the user was working in.
    private func updatePresence() {
        NSApp.setActivationPolicy(editors.isEmpty ? .accessory : .regular)
        if editors.isEmpty, !isCapturing {
            NSApp.hide(nil)
        }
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
        alert.messageText = "Snip needs permission to record the screen"
        alert.informativeText = "Turn on Snip under Privacy & Security → Screen & System Audio Recording, then quit and reopen Snip."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Not Now")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Snip is meant to start at login, so it registers itself the first time it runs from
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
            NSLog("Snip: couldn't enable Start at Login: \(error.localizedDescription)")
        }
    }

    @objc private func toggleStartAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            showAlert(title: "Couldn’t change Start at Login", message: error.localizedDescription)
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

    /// ⌘Q with a snip window open. Quitting takes the hotkey away with it, which is rarely
    /// what's wanted when the aim was to get rid of the window, so ask which was meant.
    /// The answer can be remembered (`defaults delete com.jamesleslie.Snip QuitChoice` forgets it).
    @objc func quitOrCloseWindow(_ sender: Any?) {
        guard let editor = editors.first(where: { $0.window?.isKeyWindow == true }) ?? editors.last else {
            NSApp.terminate(nil)
            return
        }

        let defaults = UserDefaults.standard
        var choice = defaults.string(forKey: "QuitChoice")
        if choice != "quit", choice != "close" {
            let alert = NSAlert()
            alert.messageText = "Quit Snip, or just close this snip?"
            alert.informativeText =
                "If you quit, the \(combo.display) shortcut stops working until you open Snip again. "
                + "If you close the window, the snip is copied and Snip stays in the menu bar."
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
        } else {
            editor.finish()
        }
    }
}
