import AppKit
import Testing
@testable import SnipIt

/// A plain image, `width` × `height` pixels: white unless told otherwise.
private func whiteImage(width: Int, height: Int, color: CGColor = .white) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(color)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

/// The colour at a pixel, counting from the top-left like the annotations do.
private func pixel(_ image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
    let context = CGContext(
        data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
    let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
    return (bytes[0], bytes[1], bytes[2])
}

private func isRed(_ p: (r: UInt8, g: UInt8, b: UInt8)) -> Bool { p.r > 220 && p.g < 90 && p.b < 90 }
private func isWhite(_ p: (r: UInt8, g: UInt8, b: UInt8)) -> Bool { p.r > 245 && p.g > 245 && p.b > 245 }
private func isYellow(_ p: (r: UInt8, g: UInt8, b: UInt8)) -> Bool { p.r > 240 && p.g > 210 && p.b < 120 }

@Suite struct FlatteningTests {
    @Test func keepsFullPixelResolution() {
        let snip = Snip(image: whiteImage(width: 400, height: 200), scale: 2)
        let flat = snip.flattened(with: [.rectangle(CGRect(x: 100, y: 40, width: 200, height: 100), width: 6)])
        #expect(flat.image.width == 400)
        #expect(flat.image.height == 200)
        #expect(flat.scale == 2)
        #expect(flat.pointSize == CGSize(width: 200, height: 100))
    }

    @Test func drawsRectangleWhereItWasPlaced() {
        let snip = Snip(image: whiteImage(width: 400, height: 200), scale: 2)
        // Top edge at y = 40, measured from the top of the image.
        let flat = snip.flattened(with: [.rectangle(CGRect(x: 100, y: 40, width: 200, height: 100), width: 6)])
        #expect(isRed(pixel(flat.image, x: 200, y: 40)))     // top edge
        #expect(isRed(pixel(flat.image, x: 200, y: 140)))    // bottom edge
        #expect(isRed(pixel(flat.image, x: 100, y: 90)))     // left edge
        #expect(isWhite(pixel(flat.image, x: 200, y: 90)))   // inside stays clear
        #expect(isWhite(pixel(flat.image, x: 200, y: 20)))   // above it
        #expect(isWhite(pixel(flat.image, x: 200, y: 170)))  // below it
    }

    @Test func drawsFreehandStroke() {
        let snip = Snip(image: whiteImage(width: 300, height: 300), scale: 2)
        let points = stride(from: 50, through: 250, by: 10).map { CGPoint(x: $0, y: 60) }
        let flat = snip.flattened(with: [.stroke(points: points, width: 6)])
        #expect(isRed(pixel(flat.image, x: 150, y: 60)))
        #expect(isWhite(pixel(flat.image, x: 150, y: 240)))  // not mirrored to the bottom
    }

    @Test func highlightTintsLightAndKeepsDarkSharp() {
        let black = Snip(image: whiteImage(width: 300, height: 300, color: .black), scale: 2)
        let across = [CGPoint(x: 50, y: 60), CGPoint(x: 250, y: 60)]
        let highlight = Annotation.highlight(points: across, width: 40)

        let onWhite = Snip(image: whiteImage(width: 300, height: 300), scale: 2).flattened(with: [highlight])
        #expect(isYellow(pixel(onWhite.image, x: 100, y: 60)))
        #expect(isYellow(pixel(onWhite.image, x: 100, y: 45)))    // a wide band, not a line
        #expect(isWhite(pixel(onWhite.image, x: 100, y: 100)))    // and no wider than asked
        #expect(isWhite(pixel(onWhite.image, x: 30, y: 60)))      // flat ends: nothing past the start

        // On a dark snip it still shows, without turning it yellow.
        let onBlack = pixel(black.flattened(with: [highlight]).image, x: 100, y: 60)
        #expect(onBlack.r > 40 && onBlack.r < 110 && onBlack.b < 30)

        // Ink is drawn over a highlight, whichever came first.
        for annotations in [[highlight, .stroke(points: across, width: 6)], [.stroke(points: across, width: 6), highlight]] {
            let flat = Snip(image: whiteImage(width: 300, height: 300), scale: 2).flattened(with: annotations)
            #expect(isRed(pixel(flat.image, x: 100, y: 60)))
            #expect(isYellow(pixel(flat.image, x: 100, y: 48)))
        }

        // Two highlights over the same place are no darker than one.
        let twice = Snip(image: whiteImage(width: 300, height: 300), scale: 2).flattened(with: [highlight, highlight])
        #expect(pixel(twice.image, x: 100, y: 60) == pixel(onWhite.image, x: 100, y: 60))

    }

    @Test func leavesAnUnannotatedSnipUntouched() {
        let snip = Snip(image: whiteImage(width: 64, height: 64), scale: 2)
        #expect(snip.flattened(with: []).image === snip.image)
    }
}

@Suite struct SmoothingTests {
    @Test func takesTheShakeOutOfALine() {
        // A line drawn left to right, shaking 3 pixels either side of y = 60.
        let shaky = stride(from: 0, through: 400, by: 2).map { x in
            CGPoint(x: CGFloat(x), y: 60 + ((x / 2) % 2 == 0 ? 3 : -3))
        }
        let smooth = Annotation.smoothed(shaky, spacing: 12)
        #expect(smooth.first == shaky.first)
        #expect(smooth.last == shaky.last)
        // Away from the two ends, which stay put, it is all but straight.
        let middle = smooth.filter { $0.x > 40 && $0.x < 360 }
        #expect(!middle.isEmpty)
        #expect(middle.allSatisfy { abs($0.y - 60) < 1 })
    }

    @Test func keepsADeliberateCorner() {
        // Across, then straight down: the corner is rounded off, not cut.
        let across = stride(from: 0, through: 200, by: 4).map { CGPoint(x: CGFloat($0), y: 0) }
        let down = stride(from: 4, through: 200, by: 4).map { CGPoint(x: 200, y: CGFloat($0)) }
        let smooth = Annotation.smoothed(across + down, spacing: 12)
        let nearest = smooth.map { hypot($0.x - 200, $0.y) }.min()!
        #expect(nearest < 12)
        #expect(smooth.contains { abs($0.x - 100) < 12 && abs($0.y) < 0.5 })      // the straight parts are untouched
        #expect(smooth.contains { abs($0.y - 100) < 12 && abs($0.x - 200) < 0.5 })
    }

    @Test func isTheSameHoweverFastItWasDrawn() {
        // The same line sampled densely (a slow hand) and sparsely (a fast one).
        let slow = stride(from: 0, through: 300, by: 1).map { CGPoint(x: CGFloat($0), y: CGFloat($0) / 3) }
        let fast = stride(from: 0, through: 300, by: 60).map { CGPoint(x: CGFloat($0), y: CGFloat($0) / 3) }
        for points in [Annotation.smoothed(slow, spacing: 12), Annotation.smoothed(fast, spacing: 12)] {
            #expect(points.count > 20)
            #expect(points.allSatisfy { abs($0.y - $0.x / 3) < 0.01 })
        }
    }

    @Test func leavesShortLinesAlone() {
        let two = [CGPoint(x: 0, y: 0), CGPoint(x: 5, y: 5)]
        #expect(Annotation.smoothed(two, spacing: 12) == two)
        #expect(Annotation.smoothed([], spacing: 12).isEmpty)
        // A click that barely moved still comes out as a line with both its ends.
        let nudge = [CGPoint(x: 10, y: 10), CGPoint(x: 10, y: 10), CGPoint(x: 11, y: 10)]
        #expect(Annotation.smoothed(nudge, spacing: 12) == [CGPoint(x: 10, y: 10), CGPoint(x: 11, y: 10)])
    }
}

@Suite struct ExportTests {
    @Test func pngRecordsRetinaScale() throws {
        let snip = Snip(image: whiteImage(width: 400, height: 200), scale: 2)
        let png = try #require(snip.pngData())
        let rep = try #require(NSBitmapImageRep(data: png))
        #expect(rep.pixelsWide == 400)
        #expect(rep.pixelsHigh == 200)
        #expect(rep.size == CGSize(width: 200, height: 100))   // pastes at its on-screen size
    }

    @Test func roundTripsThroughAFile() throws {
        let snip = Snip(image: whiteImage(width: 400, height: 200), scale: 2)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        try #require(snip.pngData()).write(to: url)
        let loaded = try #require(Snip(contentsOf: url, id: snip.id))
        #expect(loaded.id == snip.id)
        #expect(loaded.pixelSize == snip.pixelSize)
        #expect(loaded.scale == 2)
    }
}

@Suite struct CropTests {
    @Test func standaloneCopyKeepsTheSamePixels() throws {
        // White with a red rectangle, so a crop has something to get wrong.
        let source = Snip(image: whiteImage(width: 400, height: 200), scale: 2)
            .flattened(with: [.rectangle(CGRect(x: 100, y: 40, width: 200, height: 100), width: 6)]).image
        let crop = try #require(source.cropping(to: CGRect(x: 90, y: 30, width: 120, height: 60)))
        let copy = crop.standalone

        #expect(copy !== crop)
        #expect(copy.width == 120)
        #expect(copy.height == 60)
        for (x, y) in [(10, 10), (110, 10), (10, 55), (60, 30), (0, 0), (119, 59)] {
            #expect(pixel(copy, x: x, y: y) == pixel(crop, x: x, y: y))
        }
        #expect(isRed(pixel(copy, x: 110, y: 10)))     // the rectangle's top edge
        #expect(isWhite(pixel(copy, x: 60, y: 40)))    // inside it
    }
}

@Suite struct KeyComboTests {
    @Test func suggestedAreaShortcutIsCommandShiftS() {
        let combo = CaptureKind.area.suggestedShortcut
        #expect(combo.display == "⇧⌘S")
        #expect(combo.keyCode == 1)
        #expect(combo.carbonModifiers == 768)   // ⌘ (256) + ⇧ (512)
        #expect(combo.menuKeyEquivalent == "s")
        #expect(combo.menuModifierMask == [.command, .shift])
    }

    @Test func suggestedShortcutsAreAllDifferent() {
        let suggested = CaptureKind.allCases.map(\.suggestedShortcut.display)
        #expect(suggested == ["⇧⌘S", "⇧⌘W", "⇧⌘A"])
    }

    @Test func recordsAShortcutFromAKeyPress() throws {
        // What the recorder sees for ⌃⌥F5 (function keys arrive with the fn flag set too).
        let combo = try #require(KeyCombo(keyCode: 96, modifiers: [.control, .option, .function]))
        #expect(combo.display == "⌃⌥F5")
        #expect(combo.string == "ctrl+opt+f5")
        #expect(KeyCombo(string: combo.string) == combo)
    }

    @Test func roundTripsThroughText() throws {
        // Written back with the modifiers in the order macOS shows them: ⌃⌥⇧⌘.
        for text in ["shift+cmd+s", "ctrl+opt+shift+cmd+7", "opt+space", "cmd+f12"] {
            #expect(try #require(KeyCombo(string: text)).string == text)
        }
        #expect(KeyCombo(string: "Command + Shift + S")?.string == "shift+cmd+s")
    }

    @Test func parsesOtherModifiers() throws {
        let combo = try #require(KeyCombo(string: "ctrl+opt+s"))
        #expect(combo.display == "⌃⌥S")
        #expect(combo.menuModifierMask == [.control, .option])
    }

    @Test func rejectsNonsense() {
        #expect(KeyCombo(string: "s") == nil)            // no modifier would swallow a plain key
        #expect(KeyCombo(string: "shift+s") == nil)      // and ⇧S is just a capital S
        #expect(KeyCombo(keyCode: 48, modifiers: .command) == nil)   // ⌘Tab isn't on offer
        #expect(KeyCombo(string: "cmd+shift+") == nil)
        #expect(KeyCombo(string: "hyper+s") == nil)
    }
}
