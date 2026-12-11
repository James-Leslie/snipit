// The README's snipping animation: SnipIt's real selection overlay, drawn off screen over a
// staged desktop, so nothing appears on the real screen and none of it is in the picture.
// `SelectionView` is private to SelectionOverlay.swift, so make-pictures.sh compiles this as
// the tail of that file.
//
//   snipping <sample.png> <out.gif>
import ImageIO
import UniformTypeIdentifiers

@main struct OverlayGIF {
    static func main() {
        _ = NSApplication.shared
        let args = CommandLine.arguments
        guard let screen = NSScreen.screens.first(where: { $0.backingScaleFactor == 2 }) ?? NSScreen.main,
              let demo = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: args[1])))?.cgImage
        else { fatalError("no screen or demo image") }
        let scale: CGFloat = 2
        let size = screen.frame.size
        let content = CGRect(x: 476, y: 300, width: 560, height: 360)   // the chart; top-left origin, points
        let titleBar: CGFloat = 36, pad: CGFloat = 22

        // The staged desktop: a plain wallpaper (flat colour keeps the GIF small) and one
        // window with the sample chart inside it.
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        let ctx = CGContext(
            data: nil, width: Int(pixels.width), height: Int(pixels.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: 0, y: size.height); ctx.scaleBy(x: 1, y: -1)        // top-left origin
        ctx.setFillColor(CGColor(srgbRed: 0.45, green: 0.47, blue: 0.66, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))

        let window = CGRect(
            x: content.minX - pad, y: content.minY - pad - titleBar,
            width: content.width + pad * 2, height: content.height + pad * 2 + titleBar)
        let outline = CGPath(roundedRect: window, cornerWidth: 12, cornerHeight: 12, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: CGColor(gray: 0, alpha: 0.35))
        ctx.addPath(outline); ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(outline); ctx.clip()
        ctx.setFillColor(CGColor(srgbRed: 0.93, green: 0.93, blue: 0.95, alpha: 1))
        ctx.fill(CGRect(x: window.minX, y: window.minY, width: window.width, height: titleBar))
        for (i, c) in [(1.0, 0.37, 0.34), (1.0, 0.74, 0.18), (0.16, 0.78, 0.25)].enumerated() {
            ctx.setFillColor(CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: window.minX + 14 + CGFloat(i) * 20, y: window.minY + 12, width: 12, height: 12))
        }
        // Images draw upside down in a flipped context, so flip back just for this.
        ctx.translateBy(x: content.minX, y: content.maxY); ctx.scaleBy(x: 1, y: -1)
        ctx.draw(demo, in: CGRect(origin: .zero, size: content.size))
        ctx.restoreGState()
        let desktop = ctx.makeImage()!

        let view = SelectionView(shot: ScreenShot(screen: screen, image: desktop)) { _ in }
        let host = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        host.contentView = view
        view.layoutSubtreeIfNeeded()
        func event(_ type: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(
                with: type, location: CGPoint(x: p.x, y: size.height - p.y), modifierFlags: [], timestamp: 0,
                windowNumber: host.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }

        // The part of the screen the animation shows, and the size it is saved at.
        let crop = CGRect(x: window.midX - 450, y: window.midY - 300, width: 900, height: 600)
        let outSize = CGSize(width: 960, height: 640)
        let cursor = NSCursor.crosshair

        /// The overlay as it stands, with the pointer drawn at `pointer`.
        func frame(pointer: CGPoint) -> CGImage {
            view.layoutSubtreeIfNeeded()
            view.displayIfNeeded()
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(pixels.width), pixelsHigh: Int(pixels.height), bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = size
            view.cacheDisplay(in: view.bounds, to: rep)
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            cursor.image.draw(
                at: CGPoint(x: pointer.x - cursor.hotSpot.x, y: size.height - pointer.y - (cursor.image.size.height - cursor.hotSpot.y)),
                from: .zero, operation: .sourceOver, fraction: 1)
            NSGraphicsContext.current?.flushGraphics()
            NSGraphicsContext.current = nil
            let cut = rep.cgImage!.cropping(to: crop.applying(CGAffineTransform(scaleX: scale, y: scale)))!
            let small = CGContext(
                data: nil, width: Int(outSize.width), height: Int(outSize.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            small.interpolationQuality = .high
            small.draw(cut, in: CGRect(origin: .zero, size: outSize))
            return small.makeImage()!
        }

        func ease(_ t: CGFloat) -> CGFloat { t * t * (3 - 2 * t) }
        func between(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
            CGPoint(x: (a.x + (b.x - a.x) * ease(t)).rounded(), y: (a.y + (b.y - a.y) * ease(t)).rounded())
        }
        let start = CGPoint(x: crop.minX + 70, y: crop.maxY - 90)
        let corner = CGPoint(x: content.minX, y: content.minY)
        let end = CGPoint(x: content.maxX, y: content.maxY)
        var frames: [(image: CGImage, delay: Double)] = []

        // Aim: the guide lines follow the pointer to the corner of the chart.
        let aimSteps = 14
        for i in 0...aimSteps {
            let p = between(start, corner, CGFloat(i) / CGFloat(aimSteps))
            view.mouseMoved(with: event(.mouseMoved, p))
            frames.append((frame(pointer: p), i == 0 ? 0.7 : i == aimSteps ? 0.45 : 0.04))
        }
        // Drag: the selection grows to the opposite corner, then rests.
        view.mouseDown(with: event(.leftMouseDown, corner))
        let dragSteps = 18
        for i in 1...dragSteps {
            let p = between(corner, end, CGFloat(i) / CGFloat(dragSteps))
            view.mouseDragged(with: event(.leftMouseDragged, p))
            frames.append((frame(pointer: p), i == dragSteps ? 2.0 : 0.04))
        }

        let url = URL(fileURLWithPath: args[2])
        let gif = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
        CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for (image, delay) in frames {
            let timing = [kCGImagePropertyGIFDelayTime: delay, kCGImagePropertyGIFUnclampedDelayTime: delay]
            CGImageDestinationAddImage(gif, image, [kCGImagePropertyGIFDictionary: timing] as CFDictionary)
        }
        guard CGImageDestinationFinalize(gif) else { fatalError("couldn't write the GIF") }
        print("wrote \(frames.count) frames at \(Int(outSize.width))x\(Int(outSize.height))")
    }
}
