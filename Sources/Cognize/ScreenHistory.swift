import Foundation

/// Opt-in private screen timeline: periodically captures a low-res
/// screenshot, summarizes it in one line via the local model, and stores
/// timestamped entries so the user can ask "what was I reading earlier?"
@MainActor
final class ScreenHistory {
    struct Entry: Codable {
        let date: Date
        let summary: String
    }

    private(set) var entries: [Entry] = []
    private var timer: Timer?
    private var client: LLMClient { LLMClient() }
    private let maxEntries = 500

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Cognize", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("screen-history.json")
    }

    init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = saved
        }
        applySettings()
    }

    func applySettings() {
        timer?.invalidate()
        timer = nil
        let settings = AppSettings.shared
        guard settings.screenHistoryEnabled else { return }
        let interval = TimeInterval(max(2, settings.screenHistoryIntervalMin)) * 60
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.snapshot() }
        }
    }

    private func snapshot() async {
        guard let shot = try? await ScreenCapture.captureJPEGBase64(maxDimension: 1000),
              await client.isRunning() else { return }
        let prompt = "In ONE short sentence, state what the user is doing on this screen (app + activity + topic). No preamble."
        guard let summary = try? await client.complete(
            messages: [OllamaMessage(role: "user", content: prompt, images: [shot])]) else { return }
        entries.append(Entry(date: Date(),
                             summary: summary.trimmingCharacters(in: .whitespacesAndNewlines)))
        if entries.count > maxEntries { entries.removeFirst(entries.count - maxEntries) }
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
    }

    /// Recent timeline block for "what was I doing earlier" questions.
    func contextBlock(hours: Double = 12) -> String? {
        let cutoff = Date().addingTimeInterval(-hours * 3600)
        let recent = entries.filter { $0.date > cutoff }.suffix(40)
        guard !recent.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        let lines = recent.map { "\(formatter.string(from: $0.date)) — \($0.summary)" }
        return "Timeline of what the user was doing on their screen today:\n" + lines.joined(separator: "\n")
    }

    func clear() {
        entries = []
        try? FileManager.default.removeItem(at: Self.fileURL)
    }
}
