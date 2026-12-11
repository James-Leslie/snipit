import AppKit
// Draws a sample "screenshot" for the README: a small chart card. 560 x 360 pt at 2x.
let size = CGSize(width: 560, height: 360)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1120, pixelsHigh: 720, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = size
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor(srgbRed: 0.953, green: 0.957, blue: 0.969, alpha: 1).setFill()
CGRect(origin: .zero, size: size).fill()

let card = NSBezierPath(roundedRect: CGRect(x: 30, y: 30, width: 500, height: 300), xRadius: 14, yRadius: 14)
let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.12); shadow.shadowBlurRadius = 18; shadow.shadowOffset = CGSize(width: 0, height: -4)
NSGraphicsContext.saveGraphicsState(); shadow.set(); NSColor.white.setFill(); card.fill(); NSGraphicsContext.restoreGraphicsState()

func text(_ s: String, _ p: CGPoint, _ font: NSFont, _ color: NSColor, centred: Bool = false) {
    let a = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
    a.draw(at: centred ? CGPoint(x: p.x - a.size().width / 2, y: p.y) : p)
}
let ink = NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)
let grey = NSColor(srgbRed: 0.45, green: 0.47, blue: 0.52, alpha: 1)
text("Weekly sign-ups", CGPoint(x: 54, y: 284), .systemFont(ofSize: 17, weight: .semibold), ink)
text("Up 18% on last week", CGPoint(x: 54, y: 264), .systemFont(ofSize: 12), grey)

let heights: [CGFloat] = [70, 95, 80, 120, 105, 170, 135]
for (i, h) in heights.enumerated() {
    let x = 54 + CGFloat(i) * 64
    (i == 5 ? NSColor(srgbRed: 0.36, green: 0.49, blue: 0.98, alpha: 1) : NSColor(srgbRed: 0.79, green: 0.82, blue: 0.88, alpha: 1)).setFill()
    NSBezierPath(roundedRect: CGRect(x: x, y: 70, width: 40, height: h), xRadius: 5, yRadius: 5).fill()
    text(["M", "T", "W", "T", "F", "S", "S"][i], CGPoint(x: x + 20, y: 50), .systemFont(ofSize: 11, weight: .medium), grey, centred: true)
}
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
