import AppKit
import Carbon.HIToolbox

/// Covers every display with a frozen copy of what was on it and lets the user drag
/// out a region.
final class SelectionOverlay {
    private var windows: [NSWindow] = []
    private var completion: ((Capture?) -> Void)?

    init(shots: [ScreenShot]) {
        windows = shots.map { shot in
            let window = OverlayWindow(
                contentRect: shot.screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.setFrame(shot.screen.frame, display: false)
            window.level = .screenSaver
            window.isOpaque = true
            window.hasShadow = false
            window.animationBehavior = .none
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.contentView = SelectionView(shot: shot) { [weak self] capture in self?.finish(with: capture) }
            return window
        }
    }

    /// Shows the overlay and waits for the user. Returns what they dragged out, or nil if
    /// they cancelled.
    func select() async -> Capture? {
        await withCheckedContinuation { continuation in
            completion = { continuation.resume(returning: $0) }
            show()
        }
    }

    private func show() {
        NSApp.activate(ignoringOtherApps: true)
        let pointer = NSEvent.mouseLocation
        for window in windows {
            window.orderFrontRegardless()
        }
        // Key focus goes to the display the pointer is on, so Esc works straight away.
        let target = windows.first { $0.frame.contains(pointer) } ?? windows.first
        target?.makeKeyAndOrderFront(nil)
        target?.makeFirstResponder(target?.contentView)
        // The guide lines normally follow mouse-moved events; this places them before the
        // pointer has moved at all.
        (target?.contentView as? SelectionView)?.pointerMoved(toScreenPoint: pointer)
    }

    private func finish(with capture: Capture?) {
        for window in windows {
            window.orderOut(nil)
        }
        windows = []
        let completion = self.completion
        self.completion = nil
        completion?(capture)
    }
}

private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private final class SelectionView: NSView {
    private let shot: ScreenShot
    private let onFinish: (Capture?) -> Void

    private let dimLayer = CAShapeLayer()
    private let guideLayer = CAShapeLayer()
    private let borderLayer = CAShapeLayer()
    private let badge = SizeBadge()

    private var anchor: CGPoint?
    private var selection: CGRect = .zero
    /// Where the guide lines cross while aiming; nil when the pointer is on another display.
    private var pointer: CGPoint?

    init(shot: ScreenShot, onFinish: @escaping (Capture?) -> Void) {
        self.shot = shot
        self.onFinish = onFinish
        super.init(frame: CGRect(origin: .zero, size: shot.screen.frame.size))
        wantsLayer = true
        guard let layer else { return }

        layer.contents = shot.image
        layer.contentsGravity = .resize

        dimLayer.fillRule = .evenOdd
        dimLayer.fillColor = NSColor.black.withAlphaComponent(0.4).cgColor
        layer.addSublayer(dimLayer)

        // Both the guides and the selection outline are white with a dark halo, so they show
        // up over light and dark content alike.
        for line in [guideLayer, borderLayer] {
            line.fillColor = nil
            line.strokeColor = NSColor.white.cgColor
            line.shadowColor = NSColor.black.cgColor
            line.shadowOpacity = 0.5
            line.shadowRadius = 2
            line.shadowOffset = .zero
            layer.addSublayer(line)
        }
        // One device pixel: a hairline, so the guides don't hide what they cross.
        guideLayer.lineWidth = 1 / shot.scale
        guideLayer.strokeColor = NSColor.white.withAlphaComponent(0.85).cgColor
        guideLayer.lineDashPattern = [5, 4]
        borderLayer.lineWidth = 1

        badge.isHidden = true
        addSubview(badge)
        updateLayers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func layout() {
        super.layout()
        updateLayers()
    }

    // MARK: Input

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    func pointerMoved(toScreenPoint point: CGPoint) {
        guard let window else { return }
        pointer = snapped(convert(window.convertPoint(fromScreen: point), from: nil))
        updateLayers()
    }

    override func mouseMoved(with event: NSEvent) {
        pointer = snapped(convert(event.locationInWindow, from: nil))
        updateLayers()
    }

    override func mouseEntered(with event: NSEvent) {
        mouseMoved(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        pointer = nil
        updateLayers()
    }

    override func mouseDown(with event: NSEvent) {
        anchor = snapped(convert(event.locationInWindow, from: nil))
        selection = .zero
        updateLayers()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let anchor else { return }
        let point = snapped(convert(event.locationInWindow, from: nil))
        selection = CGRect(origin: anchor, size: CGSize(width: point.x - anchor.x, height: point.y - anchor.y))
            .standardized.intersection(bounds)
        updateLayers()
    }

    override func mouseUp(with event: NSEvent) {
        defer { anchor = nil }
        guard anchor != nil, selection.width >= 4, selection.height >= 4 else {
            // A stray click isn't a selection; stay open so the user can try again.
            anchor = nil
            selection = .zero
            mouseMoved(with: event)
            return
        }
        onFinish(crop(selection))
    }

    override func rightMouseDown(with event: NSEvent) {
        onFinish(nil)
    }

    override func keyDown(with event: NSEvent) {
        if Int(event.keyCode) == kVK_Escape {
            onFinish(nil)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        onFinish(nil)
    }

    // MARK: Drawing

    private func updateLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        dimLayer.frame = bounds
        guideLayer.frame = bounds
        borderLayer.frame = bounds

        // Guides are for aiming. Once a drag starts, the selection's own edges do that job.
        if let pointer, anchor == nil {
            // Offset by half a pixel so each hairline covers exactly one row or column.
            let half = 0.5 / shot.scale
            let guides = CGMutablePath()
            guides.move(to: CGPoint(x: pointer.x + half, y: bounds.minY))
            guides.addLine(to: CGPoint(x: pointer.x + half, y: bounds.maxY))
            guides.move(to: CGPoint(x: bounds.minX, y: pointer.y + half))
            guides.addLine(to: CGPoint(x: bounds.maxX, y: pointer.y + half))
            guideLayer.path = guides
        } else {
            guideLayer.path = nil
        }

        let path = CGMutablePath()
        path.addRect(bounds)
        let hasSelection = selection.width > 0 && selection.height > 0
        if hasSelection {
            path.addRect(selection)
            borderLayer.path = CGPath(rect: selection.insetBy(dx: -0.5, dy: -0.5), transform: nil)
        } else {
            borderLayer.path = nil
        }
        dimLayer.path = path

        badge.isHidden = !hasSelection
        if hasSelection {
            let scale = shot.scale
            badge.text = "\(Int((selection.width * scale).rounded())) × \(Int((selection.height * scale).rounded()))"
            let size = badge.fittingSize
            // Sits just below the bottom-right corner, moving inside when there's no room.
            var origin = CGPoint(x: selection.maxX - size.width, y: selection.minY - size.height - 8)
            if origin.y < 8 { origin.y = selection.minY + 8 }
            origin.x = max(8, min(origin.x, bounds.maxX - size.width - 8))
            badge.frame = CGRect(origin: origin, size: size)
        }
    }

    // MARK: Geometry

    /// Rounds to whole device pixels so the crop is exactly what was outlined.
    private func snapped(_ point: CGPoint) -> CGPoint {
        let scale = shot.scale
        return CGPoint(x: (point.x * scale).rounded() / scale, y: (point.y * scale).rounded() / scale)
    }

    private func crop(_ rect: CGRect) -> Capture? {
        let scale = shot.scale
        // The view's origin is bottom-left; the image's is top-left.
        let pixels = CGRect(
            x: (rect.minX * scale).rounded(),
            y: ((bounds.height - rect.maxY) * scale).rounded(),
            width: (rect.width * scale).rounded(),
            height: (rect.height * scale).rounded())
        guard let cropped = shot.image.cropping(to: pixels), let window else { return nil }
        return Capture(
            snip: Snip(image: cropped.standalone, scale: scale),
            screenRect: window.convertToScreen(convert(rect, to: nil)))
    }
}

/// The small "640 × 480" label that follows the selection.
private final class SizeBadge: NSView {
    private let label = NSTextField(labelWithString: "")

    var text: String {
        get { label.stringValue }
        set { label.stringValue = newValue }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
        layer?.cornerRadius = 6
        layer?.cornerCurve = .continuous

        label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        label.textColor = .white
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}
