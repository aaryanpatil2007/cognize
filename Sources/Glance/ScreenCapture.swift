import AppKit
import ScreenCaptureKit

enum CaptureError: LocalizedError {
    case permissionDenied
    case noDisplay

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Screen Recording permission is required. Enable it in System Settings → Privacy & Security → Screen Recording, then relaunch Glance."
        case .noDisplay:
            return "No display found to capture."
        }
    }
}

enum ScreenCapture {
    /// One-shot screenshot of the main display, excluding Glance's own
    /// windows, downscaled and JPEG-encoded for the model.
    static func captureJPEGBase64(maxDimension: CGFloat = 1440) async throws -> String {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw CaptureError.permissionDenied
        }

        guard let display = content.displays.first else { throw CaptureError.noDisplay }

        let ownWindows = content.windows.filter {
            $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier
        }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)

        let config = SCStreamConfiguration()
        let scale = min(1, maxDimension / CGFloat(max(display.width, display.height)))
        config.width = Int(CGFloat(display.width) * scale)
        config.height = Int(CGFloat(display.height) * scale)
        config.showsCursor = false

        let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)

        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else {
            throw CaptureError.noDisplay
        }
        return data.base64EncodedString()
    }
}
