import AppKit
import Testing
@testable import SnipIt

/// A plain white image, `width` × `height` pixels.
private func whiteImage(width: Int, height: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(.white)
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

    @Test func leavesAnUnannotatedSnipUntouched() {
        let snip = Snip(image: whiteImage(width: 64, height: 64), scale: 2)
        #expect(snip.flattened(with: []).image === snip.image)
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
