import SwiftUI

struct ChatMessage: Identifiable, Equatable, Codable {
    enum Role: String, Codable { case user, assistant }
    var id = UUID()
    let role: Role
    var text: String
}

struct GlanceThread: Codable, Identifiable {
    var id = UUID()
    var title = "New conversation"
    var created = Date()
    var analysis = ""
    var chat: [ChatMessage] = []
}

private struct SavedState: Codable {
    var threads: [GlanceThread]
    var currentID: UUID?
}

// Legacy single-thread format, migrated on first load.
private struct LegacyState: Codable {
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
    @Published var followUps: [String] = []
    @Published var threads: [GlanceThread] = []
    @Published var currentThreadID: UUID?
    @Published var showThreads = false
    @Published var showSettings = false

    var onToggle: (() -> Void)?

    let memory = MemoryStore()
    let screenHistory = ScreenHistory()
    private var client: OllamaClient { OllamaClient(model: AppSettings.shared.ollamaModel) }
    private var lastScreenshot: String?
    private var lastOCR: String?
    private var analysisTask: Task<Void, Never>?

    private static var stateURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Glance", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("state.json")
    }

    init() {
        load()
    }

    // MARK: Persistence & threads

    private func load() {
        guard let data = try? Data(contentsOf: Self.stateURL) else { return }
        if let saved = try? JSONDecoder().decode(SavedState.self, from: data) {
            threads = saved.threads
            if let id = saved.currentID, let thread = threads.first(where: { $0.id == id }) {
                currentThreadID = id
                analysis = thread.analysis
                chat = thread.chat
            }
        } else if let legacy = try? JSONDecoder().decode(LegacyState.self, from: data),
                  !legacy.analysis.isEmpty || !legacy.chat.isEmpty {
            var thread = GlanceThread(analysis: legacy.analysis, chat: legacy.chat)
            thread.title = "Earlier conversation"
            threads = [thread]
            currentThreadID = thread.id
            analysis = thread.analysis
            chat = thread.chat
        }
    }

    private func save() {
        syncCurrentThread()
        let state = SavedState(threads: threads, currentID: currentThreadID)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: Self.stateURL, options: .atomic)
        }
    }

    private func syncCurrentThread() {
        guard analysis.count + chat.count > 0 else { return }
        if let idx = threads.firstIndex(where: { $0.id == currentThreadID }) {
            threads[idx].analysis = analysis
            threads[idx].chat = chat
        } else {
            var thread = GlanceThread(analysis: analysis, chat: chat)
            threads.append(thread)
            currentThreadID = thread.id
            generateTitle(for: thread.id)
        }
    }

    func switchTo(threadID: UUID) {
        syncCurrentThread()
        guard let thread = threads.first(where: { $0.id == threadID }) else { return }
        analysisTask?.cancel()
        isAnalyzing = false
        currentThreadID = thread.id
        analysis = thread.analysis
        chat = thread.chat
        errorMessage = nil
        showThreads = false
        save()
    }

    func deleteThread(threadID: UUID) {
        threads.removeAll { $0.id == threadID }
        if currentThreadID == threadID {
            currentThreadID = nil
            analysis = ""
            chat = []
            errorMessage = nil
        }
        save()
    }

    /// Manual reset: archive nothing, wipe the current thread, start fresh.
    func reset() {
        analysisTask?.cancel()
        if let id = currentThreadID { threads.removeAll { $0.id == id } }
        currentThreadID = nil
        chat = []
        followUps = []
        analysis = ""
        errorMessage = nil
        isReplying = false
        save()
        beginAnalysis()
    }

    /// Keep the current conversation, start a new one alongside it.
    func newThread() {
        syncCurrentThread()
        analysisTask?.cancel()
        currentThreadID = nil
        chat = []
        followUps = []
        analysis = ""
        errorMessage = nil
        isReplying = false
        showThreads = false
        save()
        beginAnalysis()
    }

    /// Context-based follow-ups: only when the topic genuinely invites going
    /// deeper. One-and-done facts get none.
    private func generateFollowUps(question: String, answer: String) {
        Task {
            let prompt = """
            A user asked: "\(question)"
            You answered: "\(answer.prefix(600))"

            Decide if this topic naturally invites deeper exploration. If it is a simple one-and-done fact (a number, a date, a definition, a yes/no, a conversion, current weather), reply with exactly: NONE
            Otherwise reply with 2-3 short natural follow-up questions the user might ask next, one per line, no numbering, no quotes. Each under 8 words.
            """
            guard let raw = try? await client.complete(
                messages: [OllamaMessage(role: "user", content: prompt)]) else { return }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.uppercased().contains("NONE") { return }
            let items = trimmed.components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -•\"'0123456789.")) }
                .filter { $0.count > 4 && $0.count < 70 }
                .prefix(3)
            guard !items.isEmpty else { return }
            // Only surface if this is still the latest exchange.
            if chat.last?.text == answer {
                followUps = Array(items)
            }
        }
    }

    /// Search across all threads (titles + message text).
    func searchThreads(_ query: String) -> [GlanceThread] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return threads.sorted { $0.created > $1.created } }
        return threads.filter { thread in
            thread.title.lowercased().contains(q)
            || thread.analysis.lowercased().contains(q)
            || thread.chat.contains { $0.text.lowercased().contains(q) }
        }.sorted { $0.created > $1.created }
    }

    private func generateTitle(for threadID: UUID) {
        Task {
            guard let idx = threads.firstIndex(where: { $0.id == threadID }) else { return }
            let seed = String((threads[idx].analysis + " " +
                               threads[idx].chat.map(\.text).joined(separator: " ")).prefix(600))
            let prompt = "Write a 3-6 word title for this conversation. Reply with ONLY the title, no quotes:\n\(seed)"
            if let title = try? await client.complete(messages: [OllamaMessage(role: "user", content: prompt)]) {
                let clean = title.trimmingCharacters(in: CharacterSet(charactersIn: " \n\"'"))
                if !clean.isEmpty, clean.count < 60,
                   let idx = threads.firstIndex(where: { $0.id == threadID }) {
                    threads[idx].title = clean
                    save()
                }
            }
        }
    }

    // MARK: Prompts

    static let analysisPrompt = """
    You are Glance, an on-screen copilot that can see the user's screen right now. Write a briefing in Markdown, tailored ENTIRELY to what is actually on their screen — decide the structure yourself.

    Rules for structure:
    - Start with one bold, vivid sentence beginning with "Your screen" (e.g. "Your screen shows a half-finished pull request with a failing type check.").
    - Then create 2-4 sections with your own `##` headings, named for the actual content (e.g. "## The Failing Test", "## Question 3, Answered", "## What This Error Means"). NEVER use generic headings like "Deep Context", "Key Concepts", "Flow", or "Suggestions" unless nothing better fits.
    - Include a section ONLY if the screen genuinely calls for it. Ideas: direct answers to visible questions / test problems / error messages (answer them correctly with brief reasoning); useful background on the subject matter; explanations of important visible terms; concrete next steps.
    - A process diagram is OPTIONAL: include a fenced code block with language `flow` ONLY if the screen involves a real multi-step process. Each line must be `Short meaningful label -> Short meaningful label` where every label is 2-5 real words describing an actual step. Never output bare numbers, "Step 1", or empty labels. If no genuine process exists, include no flow block at all.

    Rules for math and technical content:
    - Write every formula in LaTeX, each key equation on its own line delimited by $$ ... $$ (these render as typeset math). Solve any visible math/physics/chemistry problem step by step, each step as its own $$ line with a brief reason. Never write math as plain ASCII.

    Rules for voice:
    - Speak in second person about "your screen", "your document", "your code" — as if you naturally see their screen at all times.
    - NEVER mention screenshots, images, captures, "the image", "provided", or "attached". Never explain how you can see the screen.
    - Be specific and confident; no filler, no generic advice that could apply to any screen.
    """

    static let chatSystemPrompt = """
    You are Glance, a concise, expert assistant who naturally sees the user's screen at all times. Answer questions about anything visible. When an answer has real structure, use rich Markdown: `##` section headings named for the content, bullet lists, and — only for genuine multi-step processes — a fenced `flow` code block with lines like `Meaningful label -> Meaningful label` (2-5 real words per label, never bare numbers). You may also include a fenced code block with language `actions` containing lines `OPEN <url>` or `COPY <text>` when offering the user a link to visit or text worth copying — these render as buttons. Short answers should just be a sentence or two, unadorned. For ANY math, physics, chemistry, or other technical/quantitative content: write every formula and equation in LaTeX, and put each important equation or step on its own line delimited by $$ ... $$ (these render as real typeset math). Solve problems step by step — state the approach, show each transformation as its own $$ line with a short plain-language reason, then give the final answer. Do not write math as plain ASCII like "x^2" or "sqrt(2)"; use proper LaTeX ($x^2$, $\\sqrt{2}$). Speak in second person ("your screen", "your code", "your tab"). NEVER mention screenshots, images, captures, "the image", or how you see the screen — you just see it.
    """

    // MARK: Analysis

    func panelOpened() {
        if chat.isEmpty && analysis.isEmpty && !isAnalyzing {
            beginAnalysis()
        }
    }

    func beginAnalysis() {
        analysisTask?.cancel()
        errorMessage = nil
        analysis = ""
        isAnalyzing = true

        analysisTask = Task {
            do {
                guard await client.isRunning() else { throw OllamaError.notRunning }
                let capture = try await ScreenCapture.captureWithOCR()
                lastScreenshot = capture.base64
                lastOCR = capture.text
                try Task.checkCancellation()

                var content = Self.analysisPrompt
                let ambient = ContextInfo.current(includeClipboard: false)
                if !ambient.isEmpty { content += "\n\n[\(ambient)]" }
                if let ocr = capture.text {
                    content += "\n\n[Text visible on the screen, via perfect reading — trust this over blurry pixels:\n\(ocr)]"
                }

                let messages = [OllamaMessage(role: "user", content: content,
                                              images: [capture.base64])]
                try await client.chat(messages: messages) { token in
                    Task { @MainActor in self.analysis += token }
                }
                save()
                if currentThreadID == nil { syncCurrentThread(); save() }
            } catch is CancellationError {
                // superseded by a newer analysis
            } catch {
                errorMessage = error.localizedDescription
            }
            isAnalyzing = false
        }
    }

    // MARK: Chat

    func send(_ question: String, spoken: Bool = false) {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isReplying else { return }
        chat.append(ChatMessage(role: .user, text: trimmed))
        chat.append(ChatMessage(role: .assistant, text: ""))
        isReplying = true
        followUps = []

        Task {
            do {
                let settings = AppSettings.shared

                // Fresh capture per question so answers reflect the current screen.
                if let capture = try? await ScreenCapture.captureWithOCR() {
                    lastScreenshot = capture.base64
                    lastOCR = capture.text
                }

                var contextBlocks: [String] = []
                if settings.memoryEnabled, let memoryBlock = memory.contextBlock(for: trimmed) {
                    contextBlocks.append(memoryBlock)
                }
                let ambient = ContextInfo.current(includeClipboard: settings.includeClipboard)
                if !ambient.isEmpty { contextBlocks.append("[\(ambient)]") }
                if let ocr = lastOCR {
                    contextBlocks.append("[Text visible on the screen, via perfect reading:\n\(ocr)]")
                }
                if let tool = await toolContext(for: trimmed) {
                    contextBlocks.append(tool)
                }

                var messages: [OllamaMessage] = [
                    OllamaMessage(role: "system", content: Self.chatSystemPrompt)
                ]
                for message in chat.dropLast() where !message.text.isEmpty {
                    messages.append(OllamaMessage(role: message.role == .user ? "user" : "assistant",
                                                  content: message.text))
                }
                if var last = messages.popLast() {
                    let content = (contextBlocks + [last.content]).joined(separator: "\n\n")
                    last = OllamaMessage(role: last.role, content: content,
                                         images: lastScreenshot.map { [$0] })
                    messages.append(last)
                }
                let speakAloud = spoken || settings.spokenReplies
                if speakAloud { Speaker.shared.beginStream() }
                try await client.chat(messages: messages) { token in
                    Task { @MainActor in
                        if let idx = self.chat.indices.last { self.chat[idx].text += token }
                        if speakAloud { Speaker.shared.feed(token) }
                    }
                }
                if speakAloud { Speaker.shared.endStream() }
                save()

                let reply = chat.last?.text ?? ""
                if chat.count == 2 { generateTitle(for: currentThreadID ?? UUID()) }
                generateFollowUps(question: trimmed, answer: reply)

                // Consolidate long-term memory in the background.
                if settings.memoryEnabled {
                    let exchange = "User: \(trimmed)\nAssistant: \(reply.prefix(800))"
                    let memoryClient = client
                    Task.detached { [memory] in
                        await memory.consolidate(exchange: exchange, client: memoryClient)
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

    // MARK: Tool routing

    /// Routes the question to the right free tool (all keyless):
    /// local math, weather, Wikipedia, Hacker News, arXiv, screen timeline,
    /// or general web search.
    private func toolContext(for question: String) async -> String? {
        // Pure arithmetic never needs the model.
        if let math = KnowledgeTools.calculate(question) {
            return "[\(math)]"
        }

        let decisionPrompt = """
        A user asked: "\(question)"
        Pick exactly ONE reply, nothing else:
        WEATHER: <city or place>  — current weather/forecast for a place
        WIKI: <topic>  — established encyclopedic knowledge (people, places, concepts, history, science)
        HN: <query>  — tech/startup community discussion
        ARXIV: <query>  — academic papers or research
        DICT: <single word>  — definition of a word
        CURRENCY: <amount> <FROM> <TO>  — currency conversion, e.g. "100 USD EUR"
        HISTORY  — they are asking what THEY were doing/reading/working on earlier today
        SEARCH: <short query>  — other live or recent info (news, prices, sports, current events)
        NO  — about their screen, this conversation, or things you confidently know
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

        func wrap(_ block: String) -> String {
            "[Live data — answer from this accurately and naturally; never mention this block]\n\(block)"
        }

        if let place = argument(after: "WEATHER:") {
            if let report = await Weather.current(location: place) { return wrap(report) }
            return await searchContext(query: "current weather \(place)")
        }
        if let topic = argument(after: "WIKI:") {
            if let wiki = await KnowledgeTools.wikipedia(topic) { return wrap(wiki) }
            return await searchContext(query: topic)
        }
        if let word = argument(after: "DICT:") {
            if let def = await KnowledgeTools.dictionary(word) { return wrap(def) }
            return await searchContext(query: "definition of \(word)")
        }
        if let spec = argument(after: "CURRENCY:") {
            let parts = spec.uppercased().components(separatedBy: .whitespaces).filter { !$0.isEmpty }
            if parts.count >= 3, let amount = Double(parts[0]),
               let result = await KnowledgeTools.currency(amount: amount, from: parts[1], to: parts[2]) {
                return wrap(result)
            }
            return await searchContext(query: spec + " conversion")
        }
        if let query = argument(after: "HN:") {
            if let hn = await KnowledgeTools.hackerNews(query) { return wrap(hn) }
            return await searchContext(query: query)
        }
        if let query = argument(after: "ARXIV:") {
            if let papers = await KnowledgeTools.arxiv(query) { return wrap(papers) }
            return await searchContext(query: query)
        }
        if trimmed.hasPrefix("HISTORY") {
            if let timeline = screenHistory.contextBlock() { return wrap(timeline) }
            return "[The user's screen timeline is empty — screen history may be disabled in settings. Say you don't have a record of earlier activity and suggest enabling Screen History in Glance's settings.]"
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

        if let first = results.first, let page = await WebSearch.pageText(first.url) {
            block += "\n\nContent from \(first.url):\n\(page)"
        }
        return """
        [Live web results for "\(query)" — answer from these accurately and \
        naturally; never mention this block or that a search happened]
        \(block)
        """
    }
}
