import AppKit

/// The menu bar icon: a dashed selection frame, echoing the app icon.
///
/// It's drawn in code rather than taken from an SF Symbol so that every edge lands on a
/// whole pixel, on Retina and non-Retina displays alike. That is what keeps it crisp.
enum StatusIcon {
    static func make() -> NSImage {
        let image = NSImage(size: CGSize(width: 18, height: 18), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            // Pixels per point for the display being drawn to.
            let scale = abs(context.ctm.a)
            // 3 px on Retina, 1 px otherwise: always a whole number of pixels.
            let lineWidth: CGFloat = scale >= 1.5 ? 1.5 : 1

            // The frame's outer edge sits on whole points; the stroke is centred half its
            // width inside that, so both of its edges fall on pixel boundaries.
            let outer = CGRect(x: 1, y: 2, width: 16, height: 14)
            let rect = outer.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
            let radius = 3 - lineWidth / 2
            // How far each corner runs along a side, from the outer corner. Whole points, like
            // the gap, so dash ends land on pixel boundaries too.
            let arm: CGFloat = 4
            let gap: CGFloat = 2

            let path = CGMutablePath()
            // Four rounded corners.
            for (corner, dx, dy) in [
                (CGPoint(x: rect.minX, y: rect.minY), 1.0, 1.0), (CGPoint(x: rect.maxX, y: rect.minY), -1.0, 1.0),
                (CGPoint(x: rect.maxX, y: rect.maxY), -1.0, -1.0), (CGPoint(x: rect.minX, y: rect.maxY), 1.0, -1.0),
            ] {
                let reach = arm - lineWidth / 2
                path.move(to: CGPoint(x: corner.x + dx * reach, y: corner.y))
                path.addArc(
                    tangent1End: corner, tangent2End: CGPoint(x: corner.x, y: corner.y + dy * reach), radius: radius)
                path.addLine(to: CGPoint(x: corner.x, y: corner.y + dy * reach))
            }
            // One dash in the middle of each side.
            let across = (outer.minX + arm + gap, outer.maxX - arm - gap)
            let up = (outer.minY + arm + gap, outer.maxY - arm - gap)
            for y in [rect.minY, rect.maxY] {
                path.move(to: CGPoint(x: across.0, y: y))
                path.addLine(to: CGPoint(x: across.1, y: y))
            }
            for x in [rect.minX, rect.maxX] {
                path.move(to: CGPoint(x: x, y: up.0))
                path.addLine(to: CGPoint(x: x, y: up.1))
            }

            context.setLineWidth(lineWidth)
            context.setLineCap(.butt)
            context.setLineJoin(.round)
            context.setStrokeColor(NSColor.black.cgColor)
            context.addPath(path)
            context.strokePath()
            return true
        }
        // A template image takes its colour from the menu bar, light or dark.
        image.isTemplate = true
        image.accessibilityDescription = "SnipIt"
        return image
    }
}
