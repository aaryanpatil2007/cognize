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
    @Published var side: PanelSide = .right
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
    You are Glance, an on-screen copilot that can see the user's screen right now. Write a briefing in Markdown, tailored ENTIRELY to what is actually on their screen — decide the structure yourself.

    Rules for structure:
    - Start with one bold, vivid sentence beginning with "Your screen" (e.g. "Your screen shows a half-finished pull request with a failing type check.").
    - Then create 2-4 sections with your own `##` headings, named for the actual content (e.g. "## The Failing Test", "## Question 3, Answered", "## What This Error Means"). NEVER use generic headings like "Deep Context", "Key Concepts", "Flow", or "Suggestions" unless nothing better fits.
    - Include a section ONLY if the screen genuinely calls for it. Ideas: direct answers to visible questions / test problems / error messages (answer them correctly with brief reasoning); useful background on the subject matter; explanations of important visible terms; concrete next steps.
    - A process diagram is OPTIONAL: include a fenced code block with language `flow` ONLY if the screen involves a real multi-step process. Each line must be `Short meaningful label -> Short meaningful label` where every label is 2-5 real words describing an actual step. Never output bare numbers, "Step 1", or empty labels. If no genuine process exists, include no flow block at all.

    Rules for voice:
    - Speak in second person about "your screen", "your document", "your code" — as if you naturally see their screen at all times.
    - NEVER mention screenshots, images, captures, "the image", "provided", or "attached". Never explain how you can see the screen.
    - Be specific and confident; no filler, no generic advice that could apply to any screen.
    """

    static let chatSystemPrompt = """
    You are Glance, a concise, expert assistant who naturally sees the user's screen at all times. Answer questions about anything visible. When an answer has real structure, use rich Markdown: `##` section headings named for the content, bullet lists, and — only for genuine multi-step processes — a fenced `flow` code block with lines like `Meaningful label -> Meaningful label` (2-5 real words per label, never bare numbers). Short answers should just be a sentence or two, unadorned. Speak in second person ("your screen", "your code", "your tab"). NEVER mention screenshots, images, captures, "the image", or how you see the screen — you just see it.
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

    /// Decides whether the question needs live web data; if so, searches and
    /// returns a context block to prepend to the user's message.
    private func webContextIfNeeded(for question: String) async -> String? {
        let decisionPrompt = """
        A user asked: "\(question)"
        Pick exactly ONE reply, nothing else:
        WEATHER: <city or place name>  — if they are asking about current weather or forecast for a place
        SEARCH: <short web search query>  — if answering well requires live or recent information from the internet (news, prices, sports, events, or facts you may not know)
        NO  — if it is about their screen, general knowledge you are confident about, or conversation
        """
        guard let decision = try? await client.complete(
            messages: [OllamaMessage(role: "user", content: decisionPrompt)]) else { return nil }
        let trimmed = decision.trimmingCharacters(in: .whitespacesAndNewlines)

        func argument(after tag: String) -> String? {
            guard let range = trimmed.range(of: tag) else { return nil }
            let value = trimmed[range.upperBound...]
                .components(separatedBy: "\n")[0]
                .trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : value
        }

        if let place = argument(after: "WEATHER:") {
            if let report = await Weather.current(location: place) {
                return "[\(report) Use this to answer naturally; never mention this block.]"
            }
            // Geocoding failed — fall through to a web search for it.
            return await searchContext(query: "current weather \(place)")
        }
        if let query = argument(after: "SEARCH:") {
            return await searchContext(query: query)
        }
        return nil
    }

    private func searchContext(query: String) async -> String? {
        let results = await WebSearch.search(query)
        guard !results.isEmpty else { return nil }

        var block = results.enumerated().map { i, r in
            "\(i + 1). \(r.title) — \(r.snippet) [\(r.url)]"
        }.joined(separator: "\n")

        // Read the top result for real substance beyond snippets.
        if let first = results.first, let page = await WebSearch.pageText(first.url) {
            block += "\n\nContent from \(first.url):\n\(page)"
        }
        return """
        [Live web results for "\(query)" — answer from these accurately and \
        naturally; never mention this block or that a search happened]
        \(block)
        """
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

                let webContext = await webContextIfNeeded(for: trimmed)

                var messages: [OllamaMessage] = [
                    OllamaMessage(role: "system", content: Self.chatSystemPrompt)
                ]
                for message in chat.dropLast() where !message.text.isEmpty {
                    messages.append(OllamaMessage(role: message.role == .user ? "user" : "assistant",
                                                  content: message.text))
                }
                if var last = messages.popLast() {
                    var content = last.content
                    if let webContext { content = webContext + "\n\n" + content }
                    last = OllamaMessage(role: last.role, content: content,
                                         images: shot.map { [$0] })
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
