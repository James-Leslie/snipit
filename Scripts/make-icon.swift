// Draws SnipIt's app icon and writes it as an .icns file.
// Usage: swift Scripts/make-icon.swift Resources/AppIcon.icns
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "AppIcon.icns")

func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext
    let unit = CGFloat(pixels) / 1024
    context.scaleBy(x: unit, y: unit)

    // The standard macOS icon shape: an 824pt rounded square centred on a 1024pt canvas.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.3).cgColor)
    NSColor.black.setFill()
    shape.fill()
    context.restoreGState()

    context.saveGState()
    shape.addClip()
    NSGradient(colors: [
        NSColor(srgbRed: 0.24, green: 0.25, blue: 0.29, alpha: 1),
        NSColor(srgbRed: 0.09, green: 0.09, blue: 0.11, alpha: 1),
    ])!.draw(in: body, angle: -90)
    // A faint highlight along the top edge.
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.14), NSColor.white.withAlphaComponent(0)])!
        .draw(in: CGRect(x: body.minX, y: body.maxY - 260, width: body.width, height: 260), angle: -90)
    context.restoreGState()

    // The selection: a dashed white outline.
    let selection = CGRect(x: 262, y: 322, width: 500, height: 380)
    let marquee = NSBezierPath(roundedRect: selection, xRadius: 44, yRadius: 44)
    marquee.lineWidth = 30
    marquee.lineCapStyle = .round
    marquee.setLineDash([58, 62], count: 2, phase: 29)
    NSColor.white.withAlphaComponent(0.92).setStroke()
    marquee.stroke()

    // The annotation: one red freehand stroke across it.
    let stroke = NSBezierPath()
    stroke.move(to: CGPoint(x: 352, y: 468))
    stroke.curve(to: CGPoint(x: 512, y: 548), controlPoint1: CGPoint(x: 392, y: 588), controlPoint2: CGPoint(x: 476, y: 610))
    stroke.curve(to: CGPoint(x: 672, y: 556), controlPoint1: CGPoint(x: 552, y: 480), controlPoint2: CGPoint(x: 620, y: 420))
    stroke.lineWidth = 46
    stroke.lineCapStyle = .round
    stroke.lineJoinStyle = .round
    NSColor(srgbRed: 1.0, green: 0.23, blue: 0.19, alpha: 1).setStroke()
    stroke.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("SnipIt-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try render(pixels: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try render(pixels: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
exit(iconutil.terminationStatus)
