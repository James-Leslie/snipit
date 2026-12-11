import AppKit

/// Something drawn on top of a snip. All geometry is in image pixels with the origin
/// at the top-left, so the same values draw on screen and into the flattened image.
enum Annotation {
    case stroke(points: [CGPoint], width: CGFloat)
    case rectangle(CGRect, width: CGFloat)

    static let color = NSColor(srgbRed: 1.0, green: 0.23, blue: 0.19, alpha: 1.0)

    func draw(in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(Self.color.cgColor)
        context.setFillColor(Self.color.cgColor)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch self {
        case .stroke(let points, let width):
            guard let first = points.first else { return }
            if points.count == 1 {
                // A click without a drag leaves a dot.
                context.fillEllipse(in: CGRect(x: first.x - width / 2, y: first.y - width / 2, width: width, height: width))
                return
            }
            context.setLineWidth(width)
            context.addPath(Self.smoothPath(through: points))
            context.strokePath()

        case .rectangle(let rect, let width):
            guard rect.width > 0 || rect.height > 0 else { return }
            context.setLineWidth(width)
            let radius = min(width * 1.2, rect.width / 2, rect.height / 2)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.strokePath()
        }
    }

    /// Curves through the midpoints of successive samples, which irons out mouse jitter.
    private static func smoothPath(through points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.move(to: points[0])
        for index in 1..<(points.count - 1) {
            let current = points[index]
            let next = points[index + 1]
            let mid = CGPoint(x: (current.x + next.x) / 2, y: (current.y + next.y) / 2)
            path.addQuadCurve(to: mid, control: current)
        }
        path.addLine(to: points[points.count - 1])
        return path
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
        for annotation in annotations {
            annotation.draw(in: context)
        }

        guard let result = context.makeImage() else { return self }
        var copy = self
        copy.image = result
        return copy
    }
}
