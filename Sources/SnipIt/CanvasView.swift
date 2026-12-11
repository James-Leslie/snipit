import AppKit

enum Tool {
    case draw
    case rectangle
}

/// A transparent layer over the snip that draws the annotations and turns mouse drags
/// into new ones. The image itself sits in a layer underneath, so it isn't redrawn per drag.
final class CanvasView: NSView {
    /// On-screen stroke thickness in points, whatever size the image is shown at.
    private static let strokeWidth: CGFloat = 3

    /// View points per image pixel.
    private let zoom: CGFloat

    private(set) var annotations: [Annotation] = []
    private var undone: [Annotation] = []
    private var inProgress: Annotation?
    private var dragOrigin: CGPoint?

    var tool: Tool? {
        didSet {
            window?.invalidateCursorRects(for: self)
        }
    }

    /// Called whenever the annotations change, so the toolbar can update.
    var onChange: (() -> Void)?

    var canUndo: Bool { !annotations.isEmpty }
    var canRedo: Bool { !undone.isEmpty }

    /// - Parameters:
    ///   - size: the size in points the image is shown at.
    ///   - zoom: view points per image pixel.
    init(size: CGSize, zoom: CGFloat) {
        self.zoom = zoom
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    // Never let the system drag the window from here: it caches that answer, so it can't
    // follow the tool changing. With no tool selected, mouseDown starts the drag itself.
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        if tool != nil {
            addCursorRect(bounds, cursor: .crosshair)
        }
    }

    // MARK: Editing

    func undo() {
        guard let last = annotations.popLast() else { return }
        undone.append(last)
        changed()
    }

    func redo() {
        guard let next = undone.popLast() else { return }
        annotations.append(next)
        changed()
    }

    private func commit(_ annotation: Annotation) {
        annotations.append(annotation)
        undone.removeAll()
        changed()
    }

    private func changed() {
        needsDisplay = true
        onChange?()
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        guard let tool else {
            window?.performDrag(with: event)
            return
        }
        let point = imagePoint(for: event)
        dragOrigin = point
        switch tool {
        case .draw:
            inProgress = .stroke(points: [point], width: lineWidth)
        case .rectangle:
            inProgress = .rectangle(CGRect(origin: point, size: .zero), width: lineWidth)
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragOrigin, let current = inProgress else {
            super.mouseDragged(with: event)
            return
        }
        let point = imagePoint(for: event)
        switch current {
        case .stroke(var points, let width):
            points.append(point)
            inProgress = .stroke(points: points, width: width)
        case .rectangle(_, let width):
            let size = CGSize(width: point.x - dragOrigin.x, height: point.y - dragOrigin.y)
            inProgress = .rectangle(CGRect(origin: dragOrigin, size: size).standardized, width: width)
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let finished = inProgress else {
            super.mouseUp(with: event)
            return
        }
        inProgress = nil
        dragOrigin = nil
        if case .rectangle(let rect, _) = finished, rect.width < lineWidth, rect.height < lineWidth {
            // Too small to be a deliberate rectangle.
            needsDisplay = true
            return
        }
        commit(finished)
    }

    private var lineWidth: CGFloat { Self.strokeWidth / zoom }

    private func imagePoint(for event: NSEvent) -> CGPoint {
        let point = convert(event.locationInWindow, from: nil)
        return CGPoint(x: point.x / zoom, y: point.y / zoom)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        context.saveGState()
        context.clip(to: bounds)
        context.scaleBy(x: zoom, y: zoom)
        for annotation in annotations {
            annotation.draw(in: context)
        }
        inProgress?.draw(in: context)
        context.restoreGState()
    }
}
