import AppKit

enum Tool {
    case draw
    case rectangle
    case highlight
}

/// A transparent layer over the snip that draws the annotations and turns mouse drags
/// into new ones. The image itself sits in a layer underneath, so it isn't redrawn per drag.
///
/// The canvas draws the ink. Highlights tint the snip rather than cover it, so they are
/// drawn by `highlights`, which goes between the image and the canvas.
final class CanvasView: NSView {
    /// On-screen stroke thickness in points, whatever size the image is shown at.
    fileprivate static let strokeWidth: CGFloat = 3
    /// The highlighter's, about the height of a line of text.
    fileprivate static let highlightWidth: CGFloat = 16

    /// View points per image pixel.
    private let zoom: CGFloat

    private(set) var annotations: [Annotation] = []
    private var undone: [Annotation] = []
    private var inProgress: Annotation?
    private var dragOrigin: CGPoint?

    /// The view the highlights are drawn in. It belongs directly beneath the canvas.
    let highlights: NSView
    private let tintViews: [TintView]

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
        let frame = CGRect(origin: .zero, size: size)
        highlights = NSView(frame: frame)
        tintViews = Annotation.Tint.allCases.map { TintView(frame: frame, tint: $0, zoom: zoom) }
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        highlights.wantsLayer = true
        tintViews.forEach(highlights.addSubview)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    // Never let the system drag the window from here: it caches that answer, so it can't
    // follow the tool changing. With no tool selected, mouseDown starts the drag itself.
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        if let tool {
            addCursorRect(bounds, cursor: tool.cursor)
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
        redraw()
        onChange?()
    }

    /// Redraws the annotations, with the one being drawn last.
    private func redraw() {
        needsDisplay = true
        let shown = annotations + (inProgress.map { [$0] } ?? [])
        tintViews.forEach { $0.annotations = shown }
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
        case .highlight:
            inProgress = .highlight(points: [point], width: Self.highlightWidth / zoom)
        }
        redraw()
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
        case .highlight(var points, let width):
            points.append(point)
            inProgress = .highlight(points: points, width: width)
        }
        redraw()
    }

    override func mouseUp(with event: NSEvent) {
        guard let finished = inProgress else {
            super.mouseUp(with: event)
            return
        }
        inProgress = nil
        dragOrigin = nil
        // A click with the rectangle or the highlighter is too slight to have been meant.
        let isSlip = switch finished {
        case .stroke: false
        case .rectangle(let rect, _): rect.width < lineWidth && rect.height < lineWidth
        case .highlight(let points, _): points.count < 2
        }
        if isSlip {
            redraw()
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
        Annotation.drawInk(of: annotations + (inProgress.map { [$0] } ?? []), in: context)
        context.restoreGState()
    }
}

/// One of a highlight's two tints: the highlights in plain colour, in a layer that is
/// blended into the image beneath it.
private final class TintView: NSView {
    private let tint: Annotation.Tint
    private let zoom: CGFloat

    var annotations: [Annotation] = [] {
        didSet {
            // Nothing to redraw unless there is, or was, a highlight.
            if annotations.contains(where: \.isHighlight) || oldValue.contains(where: \.isHighlight) {
                needsDisplay = true
            }
        }
    }

    init(frame: CGRect, tint: Annotation.Tint, zoom: CGFloat) {
        self.tint = tint
        self.zoom = zoom
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.compositingFilter = tint.layerFilter
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.clip(to: bounds)
        context.scaleBy(x: zoom, y: zoom)
        Annotation.drawHighlights(of: annotations, as: tint, in: context)
        context.restoreGState()
    }
}

extension Tool {
    /// Each tool's pointer is a small picture of the mark it makes.
    var cursor: NSCursor {
        switch self {
        case .draw: Self.drawCursor
        case .rectangle: Self.rectangleCursor
        case .highlight: Self.highlightCursor
        }
    }

    /// A dot of ink. A little larger than the line it draws, which would be lost on a busy snip.
    private static let drawCursor = makeCursor(size: CGSize(width: 10, height: 10)) { rect in
        let dot = NSBezierPath(ovalIn: rect.insetBy(dx: 2, dy: 2))
        edge(dot, width: 2.5)
        Annotation.color.setFill()
        dot.fill()
    }

    /// A crosshair, for placing a corner exactly, with a small rectangle beside it.
    private static let rectangleCursor = makeCursor(
        size: CGSize(width: 25, height: 23), hotSpot: CGPoint(x: 8, y: 8)
    ) { rect in
        let centre = CGPoint(x: 8, y: rect.maxY - 8)
        let cross = NSBezierPath()
        cross.move(to: CGPoint(x: centre.x - 7, y: centre.y))
        cross.line(to: CGPoint(x: centre.x + 7, y: centre.y))
        cross.move(to: CGPoint(x: centre.x, y: centre.y - 7))
        cross.line(to: CGPoint(x: centre.x, y: centre.y + 7))
        edge(cross, width: 3)
        NSColor.black.setStroke()
        cross.lineWidth = 1
        cross.stroke()

        let box = NSBezierPath(roundedRect: CGRect(x: 13.5, y: 1.5, width: 10, height: 8), xRadius: 2, yRadius: 2)
        edge(box, width: 3.5)
        Annotation.color.setStroke()
        box.lineWidth = 1.5
        box.stroke()
    }

    /// The highlighter's tip: a bar as tall as the band it draws, so it shows what a stroke
    /// along a line of text will cover.
    private static let highlightCursor = makeCursor(
        size: CGSize(width: 7, height: CanvasView.highlightWidth + 2)
    ) { rect in
        let bar = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 1.5, yRadius: 1.5)
        Annotation.Tint.darken.color.setFill()
        bar.fill()
        // Edged in grey: yellow would be lost over white, and over a highlight.
        NSColor.black.withAlphaComponent(0.6).setStroke()
        bar.lineWidth = 1
        bar.stroke()
    }

    /// A white edge behind a shape, so it shows over any snip.
    private static func edge(_ path: NSBezierPath, width: CGFloat) {
        NSColor.white.setStroke()
        path.lineWidth = width
        path.stroke()
    }

    /// A cursor drawn at 1x and 2x. `hotSpot` is measured from the top-left, and is the
    /// centre unless given.
    private static func makeCursor(size: CGSize, hotSpot: CGPoint? = nil, draw: (CGRect) -> Void) -> NSCursor {
        let image = NSImage(size: size)
        for scale in [1, 2] {
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
            else { continue }
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            draw(CGRect(origin: .zero, size: size))
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(rep)
        }
        return NSCursor(image: image, hotSpot: hotSpot ?? CGPoint(x: size.width / 2, y: size.height / 2))
    }
}
