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

    private static func capture(screens: [NSScreen]) async throws -> [ScreenShot] {
        guard hasPermission else { throw Failure.permissionDenied }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            // ScreenCaptureKit reports a revoked permission as a generic failure here.
            throw hasPermission ? error : Failure.permissionDenied
        }

        // Every display's capture is started before any is waited on, so they run side by
        // side and the wait is one capture however many displays there are.
        let captures = screens.compactMap { screen -> (NSScreen, Task<CGImage, Error>)? in
            guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { return nil }
            return (screen, Task { try await image(of: display) })
        }
        var shots: [ScreenShot] = []
        for (screen, capture) in captures {
            shots.append(ScreenShot(screen: screen, image: try await capture.value))
        }
        guard !shots.isEmpty else { throw Failure.noDisplays }
        return shots
    }

    private static func image(of display: SCDisplay) async throws -> CGImage {
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        config.width = Int((filter.contentRect.width * scale).rounded())
        config.height = Int((filter.contentRect.height * scale).rounded())
        config.showsCursor = false
        config.captureResolution = .best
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
