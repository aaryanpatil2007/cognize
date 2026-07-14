import SwiftUI

/// UserDefaults-backed settings, editable from the in-panel settings sheet.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @AppStorage("ollamaModel") var ollamaModel = "qwen2.5vl:7b"
    @AppStorage("spokenReplies") var spokenReplies = false
    @AppStorage("ttsVoice") var ttsVoice = ""
    @AppStorage("includeClipboard") var includeClipboard = false
    @AppStorage("screenHistoryEnabled") var screenHistoryEnabled = false
    @AppStorage("screenHistoryIntervalMin") var screenHistoryIntervalMin = 10
    @AppStorage("memoryEnabled") var memoryEnabled = true
}
