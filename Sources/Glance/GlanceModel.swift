import SwiftUI

struct ChatMessage: Identifiable, Equatable {
    enum Role { case user, assistant }
    let id = UUID()
    let role: Role
    var text: String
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

    static let analysisPrompt = """
    You are Glance, an on-screen research copilot. Analyze the attached screenshot of the user's screen and respond in rich Markdown with EXACTLY these sections:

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

    Do not mention that you are looking at a screenshot. Be confident and precise.
    """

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
                // Fresh screenshot so answers reflect the current screen.
                let shot = (try? await ScreenCapture.captureJPEGBase64()) ?? lastScreenshot
                var messages: [OllamaMessage] = [
                    OllamaMessage(role: "system",
                                  content: "You are Glance, a concise, expert assistant that can see the user's screen. Answer questions about anything visible, with rich Markdown when helpful.")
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
            } catch {
                if let idx = chat.indices.last, chat[idx].text.isEmpty {
                    chat[idx].text = "⚠️ \(error.localizedDescription)"
                }
            }
            isReplying = false
        }
    }
}
