import SwiftUI

struct ChatMessage: Identifiable, Equatable, Codable {
    enum Role: String, Codable { case user, assistant }
    var id = UUID()
    let role: Role
    var text: String
}

/// Persists the conversation + analysis across launches.
private struct SavedState: Codable {
    var analysis: String
    var chat: [ChatMessage]
}

@MainActor
final class GlanceModel: ObservableObject {
    @Published var isExpanded = false
    @Published var analysis: String = ""
    @Published var isAnalyzing = false
    @Published var errorMessage: String?
    @Published var chat: [ChatMessage] = []
    @Published var isReplying = false

    var onToggle: (() -> Void)?

    private let client = OllamaClient()
    private var lastScreenshot: String?
    private var analysisTask: Task<Void, Never>?

    private static var stateURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Glance", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("state.json")
    }

    init() {
        if let data = try? Data(contentsOf: Self.stateURL),
           let saved = try? JSONDecoder().decode(SavedState.self, from: data) {
            analysis = saved.analysis
            chat = saved.chat
        }
    }

    private func save() {
        let state = SavedState(analysis: analysis, chat: chat)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: Self.stateURL, options: .atomic)
        }
    }

    static let analysisPrompt = """
    You are Glance, an on-screen research copilot with the innate ability to see the user's screen. Respond in rich Markdown with EXACTLY these sections:

    ## At a Glance
    One bold, vivid sentence describing what the user is doing.

    ## On-Screen Questions
    If the screen contains any explicit questions, problems, quiz/test items, or error messages — restate each one and answer it directly and correctly, showing reasoning briefly. If there are none, write "None detected."

    ## Deep Context
    2-4 short paragraphs of genuinely useful, research-grade background about the subject matter on screen: key facts, definitions, how it works, common pitfalls. Be specific, not generic.

    ## Key Concepts
    A bullet list of 3-5 important terms visible or implied on screen, each with a one-line explanation.

    ## Flow
    A fenced code block with language `flow` containing 3-6 lines of the form `Step A -> Step B`, describing the process or logical structure of what's on screen.

    ## Suggestions
    3 concrete, actionable next steps for the user, as a numbered list.

    CRITICAL: Never mention screenshots, images, captures, or "the image" — you simply see the user's screen. Refer to it only as "your screen" or describe the content directly. Be confident and precise.
    """

    static let chatSystemPrompt = """
    You are Glance, a concise, expert assistant who can innately see the user's screen at all times. Answer questions about anything visible, with rich Markdown when helpful. CRITICAL: Never mention screenshots, images, captures, or "the image" — you simply see the screen. Refer to it only as "your screen" or describe the content directly.
    """

    /// Called when the panel expands. Only auto-analyzes a fresh chat —
    /// an ongoing conversation reopens exactly where it left off.
    func panelOpened() {
        if chat.isEmpty && analysis.isEmpty && !isAnalyzing {
            beginAnalysis()
        }
    }

    /// Manual reset: wipe the conversation and start fresh with a new analysis.
    func reset() {
        analysisTask?.cancel()
        chat = []
        analysis = ""
        errorMessage = nil
        isReplying = false
        save()
        beginAnalysis()
    }

    func beginAnalysis() {
        analysisTask?.cancel()
        errorMessage = nil
        analysis = ""
        isAnalyzing = true

        analysisTask = Task {
            do {
                guard await client.isRunning() else { throw OllamaError.notRunning }
                let shot = try await ScreenCapture.captureJPEGBase64()
                lastScreenshot = shot
                try Task.checkCancellation()
                let messages = [OllamaMessage(role: "user",
                                              content: Self.analysisPrompt,
                                              images: [shot])]
                try await client.chat(messages: messages) { token in
                    Task { @MainActor in self.analysis += token }
                }
                save()
            } catch is CancellationError {
                // superseded by a newer analysis
            } catch {
                errorMessage = error.localizedDescription
            }
            isAnalyzing = false
        }
    }

    func send(_ question: String) {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isReplying else { return }
        chat.append(ChatMessage(role: .user, text: trimmed))
        chat.append(ChatMessage(role: .assistant, text: ""))
        isReplying = true

        Task {
            do {
                // Fresh screenshot per question so answers reflect the current screen.
                let shot = (try? await ScreenCapture.captureJPEGBase64()) ?? lastScreenshot
                lastScreenshot = shot
                var messages: [OllamaMessage] = [
                    OllamaMessage(role: "system", content: Self.chatSystemPrompt)
                ]
                for message in chat.dropLast() where !message.text.isEmpty {
                    messages.append(OllamaMessage(role: message.role == .user ? "user" : "assistant",
                                                  content: message.text))
                }
                if let shot, var last = messages.popLast() {
                    last = OllamaMessage(role: last.role, content: last.content, images: [shot])
                    messages.append(last)
                }
                try await client.chat(messages: messages) { token in
                    Task { @MainActor in
                        if let idx = self.chat.indices.last { self.chat[idx].text += token }
                    }
                }
                save()
            } catch {
                if let idx = chat.indices.last, chat[idx].text.isEmpty {
                    chat[idx].text = "⚠️ \(error.localizedDescription)"
                }
            }
            isReplying = false
        }
    }
}
