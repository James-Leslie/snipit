import AppKit
import ScreenCaptureKit

/// A still image of one display, at that display's native pixel resolution.
struct ScreenShot {
    let screen: NSScreen
    let image: CGImage
    /// Pixels per point.
    var scale: CGFloat { CGFloat(image.width) / screen.frame.width }
}

/// A finished capture: the snip, and where on screen it came from.
struct Capture {
    let snip: Snip
    let screenRect: CGRect
}

enum ScreenCapture {
    enum Failure: Error {
        case permissionDenied
        case noDisplays
    }

    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Asks macOS to show its Screen Recording prompt (it only ever shows it once per app).
    static func requestPermission() { CGRequestScreenCaptureAccess() }

    /// Captures every connected display.
    static func captureAllScreens() async throws -> [ScreenShot] {
        try await capture(screens: NSScreen.screens)
    }

    /// Captures the display the pointer is on.
    static func captureScreenUnderPointer() async throws -> ScreenShot {
        guard let screen = NSScreen.underPointer, let shot = try await capture(screens: [screen]).first else {
            throw Failure.noDisplays
        }
        return shot
    }

    /// Captures the frontmost ordinary window on its own: no shadow, and transparent outside
    /// its rounded corners. Returns nil if there is no such window.
    static func captureFrontWindow() async throws -> Capture? {
        let content = try await shareableContent(excludingDesktopWindows: true)

        // The system's window list runs front to back. Layer 0 is ordinary windows, as
        // opposed to the menu bar, the Dock and overlays.
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[CFString: Any]] ?? []
        let frontToBack = list
            .filter { ($0[kCGWindowLayer] as? Int) == 0 && ($0[kCGWindowAlpha] as? Double ?? 0) > 0 }
            .compactMap { $0[kCGWindowNumber] as? CGWindowID }
        let window = frontToBack.lazy
            .compactMap { id in content.windows.first { $0.windowID == id } }
            .first { $0.frame.width >= 40 && $0.frame.height >= 40 }
        guard let window else { return nil }

        let image = try await image(with: SCContentFilter(desktopIndependentWindow: window))
        // ScreenCaptureKit measures from the top-left of the main display; AppKit from its
        // bottom-left.
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        let frame = window.frame
        return Capture(
            snip: Snip(image: image, scale: CGFloat(image.width) / frame.width),
            screenRect: CGRect(x: frame.minX, y: mainHeight - frame.maxY, width: frame.width, height: frame.height))
    }

    private static func capture(screens: [NSScreen]) async throws -> [ScreenShot] {
        let content = try await shareableContent(excludingDesktopWindows: false)

        // Every display's capture is started before any is waited on, so they run side by
        // side and the wait is one capture however many displays there are.
        let captures = screens.compactMap { screen -> (NSScreen, Task<CGImage, Error>)? in
            guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { return nil }
            return (screen, Task { try await image(with: SCContentFilter(display: display, excludingWindows: [])) })
        }
        var shots: [ScreenShot] = []
        for (screen, capture) in captures {
            shots.append(ScreenShot(screen: screen, image: try await capture.value))
        }
        guard !shots.isEmpty else { throw Failure.noDisplays }
        return shots
    }

    private static func shareableContent(excludingDesktopWindows: Bool) async throws -> SCShareableContent {
        guard hasPermission else { throw Failure.permissionDenied }
        do {
            return try await SCShareableContent.excludingDesktopWindows(excludingDesktopWindows, onScreenWindowsOnly: true)
        } catch {
            // ScreenCaptureKit reports a revoked permission as a generic failure here.
            throw hasPermission ? error : Failure.permissionDenied
        }
    }

    /// A still of whatever the filter selects, at native pixel resolution, without the pointer.
    private static func image(with filter: SCContentFilter) async throws -> CGImage {
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        config.width = Int((filter.contentRect.width * scale).rounded())
        config.height = Int((filter.contentRect.height * scale).rounded())
        config.showsCursor = false
        config.captureResolution = .best
        // Only matters for a single window: leave out the shadow macOS would add around it.
        config.ignoreShadowsSingleWindow = true
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    static var underPointer: NSScreen? {
        let pointer = NSEvent.mouseLocation
        return screens.first { $0.frame.contains(pointer) } ?? main
    }
}
