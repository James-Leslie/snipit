import AppKit

/// Something drawn on top of a snip. All geometry is in image pixels with the origin
/// at the top-left, so the same values draw on screen and into the flattened image.
enum Annotation {
    case stroke(points: [CGPoint], width: CGFloat)
    case rectangle(CGRect, width: CGFloat)
    /// A wide band drawn freehand that tints the snip instead of covering it.
    case highlight(points: [CGPoint], width: CGFloat)

    /// The colour of the ink: strokes and rectangles.
    static let color = NSColor(srgbRed: 1.0, green: 0.23, blue: 0.19, alpha: 1.0)

    /// A highlight is two tints of the snip, one over the other. Blended in rather than
    /// painted on, they leave what is underneath as sharp as it was.
    enum Tint: CaseIterable {
        /// Turns what is light yellow and leaves what is dark alone, like a highlighter on paper.
        case darken
        /// Lifts what is dark a little, so a highlight also shows on a dark snip.
        case lighten

        var color: NSColor {
            switch self {
            case .darken: NSColor(srgbRed: 1.0, green: 0.92, blue: 0.28, alpha: 1.0)
            case .lighten: NSColor(srgbRed: 0.17, green: 0.145, blue: 0.0, alpha: 1.0)
            }
        }

        var blendMode: CGBlendMode {
            switch self {
            case .darken: .multiply
            case .lighten: .screen
            }
        }

        /// The same blend, as a layer on screen is given it.
        var layerFilter: String {
            switch self {
            case .darken: "multiplyBlendMode"
            case .lighten: "screenBlendMode"
            }
        }
    }

    var isHighlight: Bool {
        if case .highlight = self { true } else { false }
    }

    /// Draws everything as it comes out in the finished image: the highlights tinting the
    /// snip, then the ink on top of them.
    static func draw(_ annotations: [Annotation], in context: CGContext) {
        for tint in Tint.allCases {
            context.saveGState()
            context.setBlendMode(tint.blendMode)
            // Drawn together and blended in once, so highlights that overlap don't show a seam.
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            drawHighlights(of: annotations, as: tint, in: context)
            context.endTransparencyLayer()
            context.restoreGState()
        }
        drawInk(of: annotations, in: context)
    }

    /// Draws the highlights in one of their two tints, as plain colour. Blending the result
    /// into the snip with that tint's blend mode is left to the caller.
    static func drawHighlights(of annotations: [Annotation], as tint: Tint, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(tint.color.cgColor)
        // Flat ends, like the tip of a highlighter.
        context.setLineCap(.butt)
        context.setLineJoin(.round)
        for case .highlight(let points, let width) in annotations {
            // A click without a drag leaves nothing.
            guard points.count > 1 else { continue }
            var line = smoothed(points, spacing: width * highlightSmoothing)
            // A flat end shows which way the line was heading there, and the first and last
            // steps of a drag are its shakiest. Leaving them out squares the ends up.
            if line.count > 4 {
                line.remove(at: line.count - 2)
                line.remove(at: 1)
            }
            context.setLineWidth(width)
            context.addPath(curve(through: line))
            context.strokePath()
        }
    }

    /// Draws the strokes and rectangles.
    static func drawInk(of annotations: [Annotation], in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(color.cgColor)
        context.setFillColor(color.cgColor)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        for annotation in annotations {
            switch annotation {
            case .stroke(let points, let width):
                guard let first = points.first else { continue }
                if points.count == 1 {
                    // A click without a drag leaves a dot.
                    context.fillEllipse(in: CGRect(x: first.x - width / 2, y: first.y - width / 2, width: width, height: width))
                    continue
                }
                context.setLineWidth(width)
                context.addPath(curve(through: smoothed(points, spacing: width * strokeSmoothing)))
                context.strokePath()

            case .rectangle(let rect, let width):
                guard rect.width > 0 || rect.height > 0 else { continue }
                context.setLineWidth(width)
                let radius = min(width * 1.2, rect.width / 2, rect.height / 2)
                context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
                context.strokePath()

            case .highlight:
                continue
            }
        }
    }

    // How far apart the samples of a line are evened out to before it is smoothed, as a
    // multiple of its width. Larger is smoother, and rounds deliberate corners more.
    private static let strokeSmoothing: CGFloat = 1.5
    private static let highlightSmoothing: CGFloat = 0.5

    /// A curve from the first point to the last that passes close by the rest.
    private static func curve(through points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.move(to: points[0])
        if points.count > 2 {
            // Curving through the midpoints of successive points leaves no corners.
            for index in 1..<(points.count - 1) {
                let current = points[index]
                let next = points[index + 1]
                let mid = CGPoint(x: (current.x + next.x) / 2, y: (current.y + next.y) / 2)
                path.addQuadCurve(to: mid, control: current)
            }
        }
        path.addLine(to: points[points.count - 1])
        return path
    }

    /// The line the hand meant: the samples evened out to about `spacing` apart, then each
    /// eased towards its neighbours. That takes out the shake of a mouse or trackpad and
    /// leaves the shape; the two ends stay where they were.
    static func smoothed(_ samples: [CGPoint], spacing: CGFloat) -> [CGPoint] {
        guard samples.count > 2, spacing > 0 else { return samples }

        // Evened out first, so the smoothing is the same however fast the pointer moved.
        var points = [samples[0]]
        /// Adds a point, filling in the way to it if it is a long way from the last.
        func add(_ point: CGPoint) {
            let last = points[points.count - 1]
            let steps = max(1, Int((hypot(point.x - last.x, point.y - last.y) / spacing).rounded(.up)))
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                points.append(CGPoint(x: last.x + (point.x - last.x) * t, y: last.y + (point.y - last.y) * t))
            }
        }
        // Samples that crowd together (a slow hand) become one point at their middle.
        var crowdStart = samples[0]
        var sum = CGPoint.zero
        var count: CGFloat = 0
        for sample in samples.dropFirst().dropLast() {
            sum.x += sample.x
            sum.y += sample.y
            count += 1
            guard hypot(sample.x - crowdStart.x, sample.y - crowdStart.y) >= spacing else { continue }
            add(CGPoint(x: sum.x / count, y: sum.y / count))
            crowdStart = sample
            sum = .zero
            count = 0
        }
        // The line always ends where the pointer did.
        add(samples[samples.count - 1])
        guard points.count > 2 else { return points }

        for _ in 0..<4 {
            var eased = points
            for index in 1..<(points.count - 1) {
                eased[index] = CGPoint(
                    x: (points[index - 1].x + 2 * points[index].x + points[index + 1].x) / 4,
                    y: (points[index - 1].y + 2 * points[index].y + points[index + 1].y) / 4)
            }
            points = eased
        }
        return points
    }
}

extension Snip {
    /// Returns a copy with the annotations drawn into the image at full pixel resolution.
    func flattened(with annotations: [Annotation]) -> Snip {
        guard !annotations.isEmpty else { return self }
        let width = image.width
        let height = image.height
        let colorSpace = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace.model == .rgb ? colorSpace : CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return self }

        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        // Annotations use a top-left origin; Core Graphics starts at the bottom-left.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        Annotation.draw(annotations, in: context)

        guard let result = context.makeImage() else { return self }
        var copy = self
        copy.image = result
        return copy
    }
}
