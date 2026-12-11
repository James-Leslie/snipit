import AppKit

/// One captured image plus what's needed to show it at the right size.
struct Snip {
    let id: UUID
    var image: CGImage
    /// Pixels per point (2 on a Retina display).
    var scale: CGFloat

    init(id: UUID = UUID(), image: CGImage, scale: CGFloat) {
        self.id = id
        self.image = image
        self.scale = max(scale, 1)
    }

    init?(contentsOf url: URL, id: UUID = UUID()) {
        guard let data = try? Data(contentsOf: url),
              let rep = NSBitmapImageRep(data: data),
              let image = rep.cgImage, rep.size.width > 0
        else { return nil }
        self.init(id: id, image: image, scale: CGFloat(rep.pixelsWide) / rep.size.width)
    }

    var pixelSize: CGSize { CGSize(width: image.width, height: image.height) }
    var pointSize: CGSize { CGSize(width: pixelSize.width / scale, height: pixelSize.height / scale) }

    /// The image sized in points, so the Retina scale is written out as DPI and apps show
    /// it at its on-screen size.
    private var bitmap: NSBitmapImageRep {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = pointSize
        return rep
    }

    func pngData() -> Data? {
        bitmap.representation(using: .png, properties: [:])
    }

    /// Puts the image on the clipboard as PNG (with TIFF alongside for older apps).
    /// Returns the PNG data, so a caller that also needs it doesn't encode twice.
    @discardableResult
    func copyToClipboard() -> Data? {
        let bitmap = bitmap
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        if let tiff = bitmap.tiffRepresentation {
            pasteboard.setData(tiff, forType: .tiff)
        }
        return png
    }

    /// Writes the image to ~/Downloads as "Snip 2026-12-11 at 13.05.22.png", never overwriting.
    func saveToDownloads() throws {
        guard let png = pngData() else { throw CocoaError(.fileWriteUnknown) }
        let downloads = try FileManager.default.url(
            for: .downloadsDirectory, in: .userDomainMask, appropriateFor: nil, create: true)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let base = "Snip \(formatter.string(from: Date()))"

        var url = downloads.appendingPathComponent(base).appendingPathExtension("png")
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = downloads.appendingPathComponent("\(base) (\(counter))").appendingPathExtension("png")
            counter += 1
        }
        try png.write(to: url, options: .withoutOverwriting)
    }
}

extension CGImage {
    /// A copy holding only its own pixels. An image made with `cropping(to:)` keeps the whole
    /// original alive, which for a snip is every pixel of the display it was cut from.
    var standalone: CGImage {
        guard let colorSpace,
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: bitsPerComponent,
                  bytesPerRow: 0, space: colorSpace, bitmapInfo: bitmapInfo.rawValue)
        else { return self }
        context.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? self
    }
}
