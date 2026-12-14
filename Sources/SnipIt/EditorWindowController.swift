import AppKit
import Carbon.HIToolbox

/// The small window a snip opens in: the image, and a toolbar for drawing on it,
/// saving it, and copying it on the way out.
final class EditorWindowController: NSWindowController, NSMenuItemValidation {
    private enum Layout {
        static let padding: CGFloat = 28
        static let toolbarGap: CGFloat = 26
        static let toolbarHeight: CGFloat = 44
        static let bottomMargin: CGFloat = 20
        static let minImageArea = CGSize(width: 120, height: 72)
        /// How much of the screen the editor may fill before the image is scaled down.
        static let maxScreenFraction: CGFloat = 0.86
        /// Where the image area starts, measured up from the bottom of the window.
        static let imageAreaBottom = bottomMargin + toolbarHeight + toolbarGap
    }

    private let snip: Snip
    var snipID: UUID { snip.id }
    private let canvas: CanvasView
    private let onFinish: (EditorWindowController, Snip, Data?) -> Void

    private var drawButton: ToolbarButton!
    private var rectangleButton: ToolbarButton!
    private var highlightButton: ToolbarButton!
    private var undoButton: ToolbarButton!
    private var saveButton: ToolbarButton!
    /// Confirms an action ("Saved to Downloads"), over the bottom of the image.
    private let toast = Bubble()
    /// Says what the toolbar button under the pointer does.
    private let tip = Bubble()
    private var isFinished = false

    /// - Parameters:
    ///   - sourceRect: where on screen the snip was taken, so the editor can open in place.
    ///   - onFinish: called once after the window has closed and the image has been copied,
    ///     with the flattened image and the PNG data that went to the clipboard.
    init(snip: Snip, sourceRect: CGRect? = nil, onFinish: @escaping (EditorWindowController, Snip, Data?) -> Void) {
        self.snip = snip
        self.onFinish = onFinish

        let sourceScreen = sourceRect.flatMap { rect in NSScreen.screens.first { $0.frame.intersects(rect) } }
        let visible = (sourceScreen ?? NSScreen.underPointer ?? NSScreen.screens[0]).visibleFrame

        let window = EditorWindow(
            contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        // The invisible title bar strip is always draggable, so the image stays below it.
        let topPadding = max(Layout.padding, window.frame.height - window.contentLayoutRect.height)
        let chromeHeight = topPadding + Layout.imageAreaBottom

        // Scale the image down only if it wouldn't otherwise fit on screen.
        let available = CGSize(
            width: visible.width * Layout.maxScreenFraction - Layout.padding * 2,
            height: visible.height * Layout.maxScreenFraction - chromeHeight)
        let natural = snip.pointSize
        let fit = min(1, available.width / natural.width, available.height / natural.height)
        let displaySize = CGSize(width: (natural.width * fit).rounded(), height: (natural.height * fit).rounded())
        canvas = CanvasView(size: displaySize, zoom: displaySize.width / snip.pixelSize.width)

        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "Snip"
        window.isReleasedWhenClosed = false
        window.animationBehavior = .utilityWindow
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }

        super.init(window: window)

        let toolbar = makeToolbar()
        let toolbarSize = toolbar.fittingSize
        let imageArea = CGSize(
            width: max(displaySize.width, Layout.minImageArea.width, toolbarSize.width - Layout.padding),
            height: max(displaySize.height, Layout.minImageArea.height))
        let contentSize = CGSize(
            width: imageArea.width + Layout.padding * 2,
            height: imageArea.height + chromeHeight)

        let background = BackgroundView(frame: CGRect(origin: .zero, size: contentSize))
        background.material = .underWindowBackground
        background.blendingMode = .behindWindow
        background.state = .active

        toolbar.frame = CGRect(
            x: ((contentSize.width - toolbarSize.width) / 2).rounded(), y: Layout.bottomMargin,
            width: toolbarSize.width, height: Layout.toolbarHeight)

        let card = makeCard(displaySize: displaySize)
        card.frame.origin = CGPoint(
            x: ((contentSize.width - displaySize.width) / 2).rounded(),
            y: (Layout.imageAreaBottom + (imageArea.height - displaySize.height) / 2).rounded())

        background.addSubview(card)
        background.addSubview(toolbar)
        background.addSubview(toast)
        background.addSubview(tip)

        window.contentView = background
        window.setContentSize(contentSize)
        position(window, on: visible, cardFrame: card.frame, sourceRect: fit == 1 ? sourceRect : nil)

        canvas.onChange = { [weak self] in self?.updateToolbar() }
        updateToolbar()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: Building

    /// The image with a soft shadow, and the annotation canvas on top of it.
    private func makeCard(displaySize: CGSize) -> NSView {
        let frame = CGRect(origin: .zero, size: displaySize)
        let card = NSView(frame: frame)
        card.wantsLayer = true
        card.shadow = NSShadow()
        card.layer?.shadowColor = NSColor.black.cgColor
        card.layer?.shadowOpacity = 0.28
        card.layer?.shadowRadius = 14
        card.layer?.shadowOffset = CGSize(width: 0, height: -5)

        let imageView = NSView(frame: frame)
        imageView.wantsLayer = true
        imageView.layer?.contents = snip.image
        imageView.layer?.contentsGravity = .resize
        imageView.layer?.minificationFilter = .trilinear
        imageView.layer?.borderColor = NSColor.black.withAlphaComponent(0.12).cgColor
        imageView.layer?.borderWidth = 0.5

        card.addSubview(imageView)
        card.addSubview(canvas.highlights)
        card.addSubview(canvas)
        return card
    }

    private func makeToolbar() -> NSView {
        drawButton = ToolbarButton(symbol: "scribble", hint: "D", label: "Draw freehand") { [weak self] in
            self?.toggle(.draw)
        }
        rectangleButton = ToolbarButton(symbol: "rectangle", hint: "R", label: "Draw a rectangle") { [weak self] in
            self?.toggle(.rectangle)
        }
        highlightButton = ToolbarButton(symbol: "highlighter", hint: "H", label: "Highlight") { [weak self] in
            self?.toggle(.highlight)
        }
        undoButton = ToolbarButton(symbol: "arrow.uturn.backward", label: "Undo  ⌘Z") { [weak self] in
            self?.undoAnnotation()
        }
        saveButton = ToolbarButton(symbol: "arrow.down.to.line", hint: "⌘S", label: "Save to Downloads") { [weak self] in
            self?.saveToDownloads()
        }
        let copyButton = ToolbarButton(
            title: "Copy", hint: "esc", style: .prominent, label: "Copy to clipboard and close"
        ) { [weak self] in
            self?.finish()
        }

        for button in [drawButton!, rectangleButton!, highlightButton!, undoButton!, saveButton!, copyButton] {
            button.onHover = { [weak self, weak button] hovering in
                guard let self, let button else { return }
                if hovering {
                    showTip(for: button)
                } else {
                    // A beat of grace, so the label carries over when moving to the next button.
                    tip.hide(after: 0.08)
                }
            }
        }

        let stack = NSStackView(views: [
            drawButton, rectangleButton, highlightButton, makeDivider(),
            undoButton, saveButton, makeDivider(), copyButton,
        ])
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 6, bottom: 6, right: 6)

        let glass = NSGlassEffectView()
        glass.cornerRadius = Layout.toolbarHeight / 2
        glass.contentView = stack
        return glass
    }

    private func makeDivider() -> NSView {
        let divider = NSBox()
        divider.boxType = .custom
        divider.borderWidth = 0
        divider.fillColor = .separatorColor
        divider.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.heightAnchor.constraint(equalToConstant: 16),
        ])
        let holder = NSView()
        holder.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(divider)
        NSLayoutConstraint.activate([
            holder.widthAnchor.constraint(equalToConstant: 9),
            holder.heightAnchor.constraint(equalToConstant: ToolbarButton.height),
            divider.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
            divider.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
        ])
        return holder
    }

    /// Opens the window with the image exactly where it was on screen when it was snipped,
    /// nudged back on screen if needed; otherwise centred.
    private func position(_ window: NSWindow, on visible: CGRect, cardFrame: CGRect, sourceRect: CGRect?) {
        var frame = window.frame
        if let sourceRect {
            frame.origin = CGPoint(x: sourceRect.minX - cardFrame.minX, y: sourceRect.minY - cardFrame.minY)
        } else {
            frame.origin = CGPoint(x: visible.midX - frame.width / 2, y: visible.midY - frame.height / 2)
        }
        frame.origin.x = max(visible.minX, min(frame.origin.x, visible.maxX - frame.width))
        frame.origin.y = max(visible.minY, min(frame.origin.y, visible.maxY - frame.height))
        window.setFrame(frame.integral, display: false)
    }

    // MARK: Labels

    private func showTip(for button: ToolbarButton) {
        guard let container = tip.superview else { return }
        let top = container.convert(CGPoint(x: button.bounds.midX, y: button.bounds.maxY), from: button)
        // A short pause before the first label; moving along the toolbar after that is instant.
        tip.show(button.label, above: CGPoint(x: top.x, y: top.y + 8), after: tip.isShowing ? 0 : 0.35)
    }

    private func showToast(_ message: String, for duration: TimeInterval = 1.6) {
        guard let container = toast.superview else { return }
        toast.show(
            message, above: CGPoint(x: container.bounds.midX, y: Layout.imageAreaBottom + 14), for: duration)
    }

    // MARK: Actions

    func toggle(_ tool: Tool) {
        canvas.tool = canvas.tool == tool ? nil : tool
        updateToolbar()
    }

    private func updateToolbar() {
        drawButton.isOn = canvas.tool == .draw
        rectangleButton.isOn = canvas.tool == .rectangle
        highlightButton.isOn = canvas.tool == .highlight
        undoButton.isEnabled = canvas.canUndo
    }

    // The actions below are also the targets of the File and Edit menus, which is where
    // their ⌘ shortcuts come from.

    @objc func undoAnnotation(_ sender: Any? = nil) { canvas.undo() }
    @objc func redoAnnotation(_ sender: Any? = nil) { canvas.redo() }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undoAnnotation(_:)): canvas.canUndo
        case #selector(redoAnnotation(_:)): canvas.canRedo
        default: true
        }
    }

    private var flattened: Snip { snip.flattened(with: canvas.annotations) }

    @objc func saveToDownloads(_ sender: Any? = nil) {
        do {
            try flattened.saveToDownloads()
            saveButton.flash(symbol: "checkmark")
            showToast("Saved to Downloads")
        } catch {
            showToast("Couldn’t save: \(error.localizedDescription)", for: 4)
        }
    }

    @objc func copyImage(_ sender: Any? = nil) {
        flattened.copyToClipboard()
        showToast("Copied")
    }

    /// Closes the window and copies the annotated image.
    @objc func finish(_ sender: Any? = nil) {
        guard !isFinished else { return }
        isFinished = true
        let result = flattened
        // Close first: encoding a large image takes a moment, and the window shouldn't linger.
        window?.close()
        let png = result.copyToClipboard()
        onFinish(self, result, png)
    }
}

private final class EditorWindow: NSWindow {
    private var editor: EditorWindowController? { windowController as? EditorWindowController }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard modifiers.isDisjoint(with: [.command, .control, .option]) else {
            super.keyDown(with: event)
            return
        }
        if Int(event.keyCode) == kVK_Escape {
            editor?.finish()
            return
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "d": editor?.toggle(.draw)
        case "r": editor?.toggle(.rectangle)
        case "h": editor?.toggle(.highlight)
        default: super.keyDown(with: event)
        }
    }
}

/// The window's backdrop. Dragging it (or anything on it that doesn't want the click)
/// moves the window.
private final class BackgroundView: NSVisualEffectView {
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

/// A small dark label that fades in and out: hover labels and confirmations.
private final class Bubble: NSView {
    private let label = NSTextField(labelWithString: "")
    /// The one thing this bubble is waiting to do next. Scheduling another replaces it.
    private var pending: DispatchWorkItem?
    private(set) var isShowing = false

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.8).cgColor
        layer?.cornerCurve = .continuous
        alphaValue = 0
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .white
        label.lineBreakMode = .byTruncatingMiddle
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // Never gets in the way of a click.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// - Parameters:
    ///   - anchor: the centre of the bubble's bottom edge, in the superview's coordinates.
    ///   - delay: how long to wait before appearing.
    ///   - duration: how long to stay before fading out; nil stays until `hide`.
    func show(_ message: String, above anchor: CGPoint, after delay: TimeInterval = 0, for duration: TimeInterval? = nil) {
        schedule(after: delay) { [weak self] in
            guard let self else { return }
            place(message, above: anchor)
            fade(to: 1, over: isShowing ? 0 : 0.12)
            isShowing = true
            if let duration {
                hide(after: duration, over: 0.35)
            }
        }
    }

    func hide(after delay: TimeInterval = 0, over duration: TimeInterval = 0.12) {
        schedule(after: delay) { [weak self] in
            self?.isShowing = false
            self?.fade(to: 0, over: duration)
        }
    }

    private func schedule(after delay: TimeInterval, _ action: @escaping () -> Void) {
        pending?.cancel()
        pending = nil
        guard delay > 0 else { return action() }
        let work = DispatchWorkItem(block: action)
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func place(_ message: String, above anchor: CGPoint) {
        let container = superview?.bounds ?? CGRect(x: 0, y: 0, width: 400, height: 300)
        label.stringValue = message
        label.sizeToFit()
        let size = CGSize(
            width: min(label.frame.width + 22, container.width - 16), height: label.frame.height + 8)
        let x = max(8, min(anchor.x - size.width / 2, container.width - size.width - 8))
        frame = CGRect(x: x.rounded(), y: anchor.y.rounded(), width: size.width, height: size.height)
        label.frame = CGRect(x: 11, y: 4, width: size.width - 22, height: label.frame.height)
        layer?.cornerRadius = size.height / 2
    }

    private func fade(to alpha: CGFloat, over duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            animator().alphaValue = alpha
        }
    }
}
