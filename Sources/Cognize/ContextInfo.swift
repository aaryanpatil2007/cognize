import AppKit

/// Ambient context: frontmost app, window title, and (optionally) clipboard.
@MainActor
enum ContextInfo {
    static func current(includeClipboard: Bool) -> String {
        var parts: [String] = []

        if let app = NSWorkspace.shared.frontmostApplication?.localizedName {
            var line = "Frontmost app: \(app)"
            if let title = frontWindowTitle() {
                line += " — window: \"\(title)\""
            }
            parts.append(line)
        }

        if includeClipboard,
           let clip = NSPasteboard.general.string(forType: .string)?
               .trimmingCharacters(in: .whitespacesAndNewlines),
           !clip.isEmpty, clip.count < 2000 {
            parts.append("Clipboard contents: \(clip.prefix(800))")
        }

        return parts.joined(separator: "\n")
    }

    private static func frontWindowTitle() -> String? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return nil }
        for window in windows {
            guard let ownerPID = window[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID == pid,
                  let title = window[kCGWindowName as String] as? String,
                  !title.isEmpty else { continue }
            return title
        }
        return nil
    }
}
