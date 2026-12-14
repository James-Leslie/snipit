import AppKit
import ImageIO
import UniformTypeIdentifiers

// The README's editing animation: the real editor window, drawn on by handing its canvas
// mouse events in-process, and photographed frame by frame with `screencapture -l`. The
// window sits behind everything else for the few seconds this takes.
//
//   editing <sample.png> <out.gif>
@main struct EditorGIF {
    static func pump(_ seconds: Double = 0.08) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    static func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        for sub in view.subviews { if let match = find(type, in: sub) { return match } }
        return nil
    }

    static func main() {
        let args = CommandLine.arguments
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        guard let snip = Snip(contentsOf: URL(fileURLWithPath: args[1])) else { fatalError("can't read image") }
        let editor = EditorWindowController(snip: snip) { _, _, _ in }
        guard let window = editor.window, let content = window.contentView,
              let canvas = find(CanvasView.self, in: content) else { fatalError("no editor") }
        window.order(.below, relativeTo: 0)     // on screen, but behind everything and without focus
        pump(0.6)

        let outSize = CGSize(width: 960, height: 640)
        let fit = outSize.width / 900           // the same scale as the snipping animation
        var cursor = Tool.draw.cursor
        let shotPath = NSTemporaryDirectory() + "snip-editing-frame.png"

        /// The window as it is on screen now, on the backdrop, with the pointer at `pointer`
        /// (a point in the image, top-left origin).
        func frame(pointer: CGPoint) -> CGImage {
            pump()
            let capture = Process()
            capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            capture.arguments = ["-x", "-o", "-l", String(window.windowNumber), shotPath]
            try! capture.run(); capture.waitUntilExit()
            guard let shot = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: shotPath)))?.cgImage
            else { fatalError("screencapture gave nothing") }

            let ctx = CGContext(
                data: nil, width: Int(outSize.width), height: Int(outSize.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.interpolationQuality = .high
            ctx.setFillColor(CGColor(srgbRed: 0.45, green: 0.47, blue: 0.66, alpha: 1))
            ctx.fill(CGRect(origin: .zero, size: outSize))
            let size = CGSize(width: window.frame.width * fit, height: window.frame.height * fit)
            let origin = CGPoint(x: ((outSize.width - size.width) / 2).rounded(), y: ((outSize.height - size.height) / 2).rounded())
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: CGColor(gray: 0, alpha: 0.4))
            ctx.draw(shot, in: CGRect(origin: origin, size: size))
            ctx.restoreGState()

            let inWindow = canvas.convert(pointer, to: nil)
            let hot = CGPoint(x: origin.x + inWindow.x * fit, y: origin.y + inWindow.y * fit)
            var rect = CGRect(origin: .zero, size: cursor.image.size)
            if let image = cursor.image.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
                let w = cursor.image.size.width * fit, h = cursor.image.size.height * fit
                ctx.draw(image, in: CGRect(
                    x: hot.x - cursor.hotSpot.x * fit, y: hot.y - (cursor.image.size.height - cursor.hotSpot.y) * fit, width: w, height: h))
            }
            return ctx.makeImage()!
        }

        func event(_ type: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(
                with: type, location: canvas.convert(p, to: nil), modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        func ease(_ t: CGFloat) -> CGFloat { t * t * (3 - 2 * t) }
        func between(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * ease(t), y: a.y + (b.y - a.y) * ease(t))
        }
        /// A slightly wavy line under the chart's subtitle, as a hand would draw it.
        func underline(_ t: CGFloat) -> CGPoint {
            CGPoint(x: 54 + 122 * t, y: 101 + sin(t * .pi * 5) * 1.6 - t * 1.5)
        }
        let boxStart = CGPoint(x: 362, y: 108), boxEnd = CGPoint(x: 426, y: 320)
        var frames: [(image: CGImage, delay: Double)] = []

        // Draw: freehand, with D.
        editor.toggle(.draw)
        frames.append((frame(pointer: underline(0)), 0.9))
        canvas.mouseDown(with: event(.leftMouseDown, underline(0)))
        let strokeSteps = 16
        for i in 1...strokeSteps {
            let p = underline(CGFloat(i) / CGFloat(strokeSteps))
            canvas.mouseDragged(with: event(.leftMouseDragged, p))
            if i == strokeSteps { canvas.mouseUp(with: event(.leftMouseUp, p)) }
            frames.append((frame(pointer: p), i == strokeSteps ? 0.6 : 0.04))
        }

        // Rectangle, with R.
        editor.toggle(.rectangle)
        cursor = Tool.rectangle.cursor
        let moveSteps = 8
        for i in 1...moveSteps {
            let p = between(underline(1), boxStart, CGFloat(i) / CGFloat(moveSteps))
            frames.append((frame(pointer: p), i == moveSteps ? 0.4 : 0.04))
        }
        canvas.mouseDown(with: event(.leftMouseDown, boxStart))
        let boxSteps = 14
        for i in 1...boxSteps {
            let p = between(boxStart, boxEnd, CGFloat(i) / CGFloat(boxSteps))
            canvas.mouseDragged(with: event(.leftMouseDragged, p))
            if i == boxSteps { canvas.mouseUp(with: event(.leftMouseUp, p)) }
            frames.append((frame(pointer: p), i == boxSteps ? 0.6 : 0.04))
        }

        // Highlight, with H.
        editor.toggle(.highlight)
        cursor = Tool.highlight.cursor
        /// Across the chart's title, drifting a little as a hand does.
        func title(_ t: CGFloat) -> CGPoint {
            CGPoint(x: 52 + 136 * t, y: 66 + sin(t * .pi * 3) * 1.2)
        }
        for i in 1...moveSteps {
            let p = between(boxEnd, title(0), CGFloat(i) / CGFloat(moveSteps))
            frames.append((frame(pointer: p), i == moveSteps ? 0.4 : 0.04))
        }
        canvas.mouseDown(with: event(.leftMouseDown, title(0)))
        let highlightSteps = 14
        for i in 1...highlightSteps {
            let p = title(CGFloat(i) / CGFloat(highlightSteps))
            canvas.mouseDragged(with: event(.leftMouseDragged, p))
            if i == highlightSteps { canvas.mouseUp(with: event(.leftMouseUp, p)) }
            frames.append((frame(pointer: p), i == highlightSteps ? 2.4 : 0.04))
        }
        window.orderOut(nil)
        try? FileManager.default.removeItem(atPath: shotPath)

        let gif = CGImageDestinationCreateWithURL(
            URL(fileURLWithPath: args[2]) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
        CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for (image, delay) in frames {
            let timing = [kCGImagePropertyGIFDelayTime: delay, kCGImagePropertyGIFUnclampedDelayTime: delay]
            CGImageDestinationAddImage(gif, image, [kCGImagePropertyGIFDictionary: timing] as CFDictionary)
        }
        guard CGImageDestinationFinalize(gif) else { fatalError("couldn't write the GIF") }
        print("wrote \(frames.count) frames; window \(Int(window.frame.width))x\(Int(window.frame.height)) pt")
    }
}
