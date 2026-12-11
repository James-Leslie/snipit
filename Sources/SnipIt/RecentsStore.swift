import AppKit
import ImageIO

/// Keeps the last few snips as PNG files in ~/Library/Application Support/SnipIt/Recents,
/// so the menu can offer them again after a restart.
final class RecentsStore {
    struct Entry {
        let id: UUID
        let url: URL
        let date: Date
    }

    /// What the menu shows for an entry.
    struct Preview {
        let thumbnail: NSImage
        let pixelSize: CGSize
    }

    static let limit = 10

    private let directory: URL
    private let fileManager = FileManager.default
    /// Previews already made, each valid for the file date it was made from.
    private var previews: [UUID: (date: Date, preview: Preview)] = [:]

    init() {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        directory = support.appendingPathComponent("SnipIt/Recents", isDirectory: true)
    }

    /// Newest first.
    func entries() -> [Entry] {
        let urls = (try? fileManager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return urls.compactMap { url -> Entry? in
            guard url.pathExtension == "png",
                  let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                  let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            else { return nil }
            return Entry(id: id, url: url, date: date)
        }
        .sorted { $0.date > $1.date }
    }

    /// Adds the snip, or replaces the stored copy if it's already there, and drops the oldest
    /// beyond the limit. Pass `png` if the image has already been encoded.
    func save(_ snip: Snip, png: Data? = nil) {
        guard let png = png ?? snip.pngData() else { return }
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try png.write(to: directory.appendingPathComponent("\(snip.id.uuidString).png"), options: .atomic)
        } catch {
            NSLog("SnipIt: couldn't store recent snip: \(error.localizedDescription)")
            return
        }
        for stale in entries().dropFirst(Self.limit) {
            remove(stale)
        }
    }

    func load(_ entry: Entry) -> Snip? {
        Snip(contentsOf: entry.url, id: entry.id)
    }

    /// A small picture and the dimensions for the menu. Making one means decoding the whole
    /// PNG, so each is kept until its file changes.
    func preview(for entry: Entry) -> Preview? {
        if let cached = previews[entry.id], cached.date == entry.date {
            return cached.preview
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 128,
        ]
        guard let source = CGImageSourceCreateWithURL(entry.url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }

        let preview = Preview(
            // Twice the pixels of its point size, to stay sharp on a Retina menu.
            thumbnail: NSImage(cgImage: image, size: CGSize(width: image.width / 2, height: image.height / 2)),
            pixelSize: CGSize(width: width, height: height))
        previews[entry.id] = (entry.date, preview)
        return preview
    }

    func clear() {
        entries().forEach(remove)
    }

    private func remove(_ entry: Entry) {
        try? fileManager.removeItem(at: entry.url)
        previews[entry.id] = nil
    }
}
