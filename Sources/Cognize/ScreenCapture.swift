import AppKit
import ScreenCaptureKit
import Vision

enum CaptureError: LocalizedError {
    case permissionDenied
    case noDisplay

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Screen Recording permission is required. Enable it in System Settings → Privacy & Security → Screen Recording, then relaunch Cognize."
        case .noDisplay:
            return "No display found to capture."
        }
    }
}

enum ScreenCapture {
    /// True if Screen Recording is granted to THIS app right now.
    static var isAuthorized: Bool { CGPreflightScreenCaptureAccess() }

    /// Triggers the one-time system Screen Recording prompt if needed.
    /// Call at launch so the grant binds cleanly to the app.
    @discardableResult
    static func requestAccess() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        return CGRequestScreenCaptureAccess()
    }

    /// Screenshot + on-device OCR. The recognized text dramatically improves
    /// the model's accuracy on dense screen text (code, docs, spreadsheets).
    static func captureWithOCR(maxDimension: CGFloat = 1440) async throws -> (base64: String, text: String?) {
        let cgImage = try await captureCGImage(maxDimension: maxDimension)

        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else {
            throw CaptureError.noDisplay
        }

        let text = try? ocr(cgImage: cgImage)
        return (data.base64EncodedString(), text)
    }

    private static func ocr(cgImage: CGImage) throws -> String? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: cgImage).perform([request])
        let lines = request.results?.compactMap { $0.topCandidates(1).first?.string } ?? []
        let joined = lines.joined(separator: "\n")
        return joined.count > 20 ? String(joined.prefix(4000)) : nil
    }

    /// One-shot screenshot of the main display, excluding Cognize's own
    /// windows, downscaled and JPEG-encoded for the model.
    static func captureJPEGBase64(maxDimension: CGFloat = 1440) async throws -> String {
        let cgImage = try await captureCGImage(maxDimension: maxDimension)
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else {
            throw CaptureError.noDisplay
        }
        return data.base64EncodedString()
    }

    private static func captureCGImage(maxDimension: CGFloat) async throws -> CGImage {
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

        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}
