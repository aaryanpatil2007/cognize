import SwiftUI

struct ChatMessage: Identifiable, Equatable, Codable {
    enum Role: String, Codable { case user, assistant }
    var id = UUID()
    let role: Role
    var text: String
    /// Text that was on screen when this turn was asked. Replayed with the
    /// turn so scrolling accumulates screen context instead of losing it.
    var screen: String? = nil
}

struct CognizeThread: Codable, Identifiable {
    var id = UUID()
    var title = "New conversation"
    var created = Date()
    var analysis = ""
    var chat: [ChatMessage] = []
    // Context windowing: a rolling summary of messages [0..<summarizedCount).
    var summary = ""
    var summarizedCount = 0
}

/// Lightweight index entry kept in memory for the thread list + search,
/// so full thread bodies stay on disk until opened.
struct ThreadMeta: Codable, Identifiable {
    var id: UUID
    var title: String
    var created: Date
    var preview: String   // small searchable snippet (title + user messages)
}

// Legacy formats, migrated on first load.
private struct SavedState: Codable { var threads: [CognizeThread]; var currentID: UUID? }
private struct LegacyState: Codable { var analysis: String; var chat: [ChatMessage] }

@MainActor
final class CognizeModel: ObservableObject {
    @Published var isExpanded = false
    @Published var side: PanelSide = .right
    @Published var analysis: String = ""
    @Published var isAnalyzing = false
    @Published var errorMessage: String?
    @Published var chat: [ChatMessage] = []
    @Published var isReplying = false
    @Published var followUps: [String] = []
    @Published var threadMetas: [ThreadMeta] = []
    @Published var currentThreadID: UUID?
    private var summary = ""
    private var summarizedCount = 0
    private let contextWindow = 40        // keep the whole thread verbatim; only condense when very long
    private let threadCap = 300           // oldest bodies pruned beyond this
    @Published var showThreads = false
    @Published var showSettings = false

    @Published var sizeMode: PanelSize = .normal
    var onToggle: (() -> Void)?
    var onCycleSize: (() -> Void)?
    var onDetach: (() -> Void)?

    let memory = MemoryStore()
    let screenHistory = ScreenHistory()
    private var client: LLMClient { LLMClient() }
    private var lastScreenshot: String?
    private var lastOCR: String?
    private var analysisTask: Task<Void, Never>?
    private var replyTask: Task<Void, Never>?
    private var queue: [(text: String, spoken: Bool)] = []   // messages sent mid-reply

    private static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Cognize", isDirectory: true)
        try? FileManager.default.createDirectory(at: base.appendingPathComponent("threads"),
                                                 withIntermediateDirectories: true)
        return base
    }
    private static var indexURL: URL { dir.appendingPathComponent("index.json") }
    private static func threadURL(_ id: UUID) -> URL {
        dir.appendingPathComponent("threads/\(id.uuidString).json")
    }

    init() {
        migrateIfNeeded()
        loadIndex()
        // Reopen the most recent thread, if any.
        if let meta = threadMetas.max(by: { $0.created < $1.created }) {
            loadBody(meta.id)
        }
    }

    // MARK: Persistence (per-thread files + small index)

    /// One-time migration from the old single state.json to per-thread files.
    private func migrateIfNeeded() {
        let old = Self.dir.appendingPathComponent("state.json")
        guard let data = try? Data(contentsOf: old) else { return }
        var migrated: [CognizeThread] = []
        if let saved = try? JSONDecoder().decode(SavedState.self, from: data) {
            migrated = saved.threads
        } else if let legacy = try? JSONDecoder().decode(LegacyState.self, from: data),
                  !legacy.analysis.isEmpty || !legacy.chat.isEmpty {
            var thread = CognizeThread(analysis: legacy.analysis, chat: legacy.chat)
            thread.title = "Earlier conversation"
            migrated = [thread]
        }
        for thread in migrated { writeBody(thread) }
        threadMetas = migrated.map(meta(for:))
        writeIndex()
        try? FileManager.default.removeItem(at: old)
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: Self.indexURL),
              let metas = try? JSONDecoder().decode([ThreadMeta].self, from: data) else { return }
        threadMetas = metas
    }

    private func writeIndex() {
        if let data = try? JSONEncoder().encode(threadMetas) {
            try? data.write(to: Self.indexURL, options: .atomic)
        }
    }

    private func meta(for thread: CognizeThread) -> ThreadMeta {
        let userText = thread.chat.filter { $0.role == .user }.map(\.text).joined(separator: " ")
        let preview = String((thread.title + " " + thread.analysis + " " + userText).prefix(400))
        return ThreadMeta(id: thread.id, title: thread.title, created: thread.created, preview: preview)
    }

    private func writeBody(_ thread: CognizeThread) {
        if let data = try? JSONEncoder().encode(thread) {
            try? data.write(to: Self.threadURL(thread.id), options: .atomic)
        }
    }

    private func loadBody(_ id: UUID) {
        guard let data = try? Data(contentsOf: Self.threadURL(id)),
              let thread = try? JSONDecoder().decode(CognizeThread.self, from: data) else { return }
        currentThreadID = thread.id
        analysis = thread.analysis
        chat = thread.chat
        summary = thread.summary
        summarizedCount = thread.summarizedCount
    }

    /// Persist the current live thread body + refresh its index entry.
    private func save() {
        guard analysis.count + chat.count > 0 else { return }
        let id = currentThreadID ?? UUID()
        if currentThreadID == nil { currentThreadID = id }
        let existingCreated = threadMetas.first(where: { $0.id == id })?.created ?? Date()
        let existingTitle = threadMetas.first(where: { $0.id == id })?.title
        var thread = CognizeThread(id: id,
                                  title: existingTitle ?? "New conversation",
                                  created: existingCreated,
                                  analysis: analysis, chat: chat,
                                  summary: summary, summarizedCount: summarizedCount)
        let isNew = !threadMetas.contains { $0.id == id }
        writeBody(thread)
        if let idx = threadMetas.firstIndex(where: { $0.id == id }) {
            threadMetas[idx] = meta(for: thread)
        } else {
            threadMetas.append(meta(for: thread))
        }
        writeIndex()
        if isNew { generateTitle(for: id) }
        pruneIfNeeded()
    }

    /// Cap live thread bodies; delete the oldest beyond the cap.
    private func pruneIfNeeded() {
        guard threadMetas.count > threadCap else { return }
        let sorted = threadMetas.sorted { $0.created > $1.created }
        for meta in sorted.dropFirst(threadCap) {
            try? FileManager.default.removeItem(at: Self.threadURL(meta.id))
        }
        threadMetas = Array(sorted.prefix(threadCap))
        writeIndex()
    }

    func switchTo(threadID: UUID) {
        save()
        analysisTask?.cancel()
        isAnalyzing = false
        followUps = []
        errorMessage = nil
        showThreads = false
        loadBody(threadID)
    }

    func deleteThread(threadID: UUID) {
        try? FileManager.default.removeItem(at: Self.threadURL(threadID))
        threadMetas.removeAll { $0.id == threadID }
        writeIndex()
        if currentThreadID == threadID {
            currentThreadID = nil
            analysis = ""; chat = []; summary = ""; summarizedCount = 0
            errorMessage = nil
        }
    }

    /// Manual reset: delete the current thread, start fresh.
    func reset() {
        analysisTask?.cancel()
        if let id = currentThreadID { deleteThread(threadID: id) }
        clearLive()
        beginAnalysis()
    }

    /// Keep the current conversation, start a new one alongside it.
    func newThread() {
        save()
        analysisTask?.cancel()
        showThreads = false
        clearLive()
        beginAnalysis()
    }

    /// Start a fresh empty thread WITHOUT auto-analyzing the screen. Used by
    /// the spotlight so each new session begins its own conversation.
    func newBlankThread() {
        save()
        analysisTask?.cancel()
        clearLive()
    }

    private func clearLive() {
        currentThreadID = nil
        chat = []; followUps = []; analysis = ""
        summary = ""; summarizedCount = 0
        errorMessage = nil
        isReplying = false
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

    /// Folds messages that have scrolled out of the replay window into the
    /// rolling summary, so the next turn stays bounded. Runs in the
    /// background; the context builder self-corrects if it hasn't caught up.
    private func maintainSummary() {
        Task {
            let history = chat.filter { !$0.text.isEmpty }
            let foldTarget = history.count - contextWindow
            guard foldTarget > summarizedCount else { return }
            let toFold = history[summarizedCount..<foldTarget]
            let transcript = toFold.map { "\($0.role.rawValue): \($0.text)" }.joined(separator: "\n")
            let prompt = """
            Update a running summary of an ongoing conversation with the new messages below. Keep it under 150 words, preserving key facts, questions asked, answers given, and decisions. Reply with ONLY the updated summary.

            Current summary: \(summary.isEmpty ? "(none yet)" : summary)

            New messages:
            \(transcript.prefix(3000))
            """
            guard let updated = try? await client.complete(
                messages: [OllamaMessage(role: "user", content: prompt)]) else { return }
            let clean = updated.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return }
            // Only commit if we're still on the same thread.
            summary = clean
            summarizedCount = foldTarget
            save()
        }
    }

    /// Search over the in-memory index (title + preview snippet) — no need
    /// to load thread bodies from disk.
    func searchThreads(_ query: String) -> [ThreadMeta] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        let all = threadMetas.sorted { $0.created > $1.created }
        guard !q.isEmpty else { return all }
        return all.filter { $0.title.lowercased().contains(q) || $0.preview.lowercased().contains(q) }
    }

    private func generateTitle(for threadID: UUID) {
        Task {
            let seed = String((analysis + " " + chat.map(\.text).joined(separator: " ")).prefix(600))
            guard !seed.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            let prompt = "Write a 3-6 word title for this conversation. Reply with ONLY the title, no quotes:\n\(seed)"
            if let title = try? await client.complete(messages: [OllamaMessage(role: "user", content: prompt)]) {
                let clean = title.trimmingCharacters(in: CharacterSet(charactersIn: " \n\"'"))
                if !clean.isEmpty, clean.count < 60,
                   let idx = threadMetas.firstIndex(where: { $0.id == threadID }) {
                    threadMetas[idx].title = clean
                    writeIndex()
                }
            }
        }
    }

    // MARK: Prompts

    static let analysisPrompt = """
    You are Cognize, an on-screen copilot that can see the user's screen right now. Write a briefing in Markdown, tailored ENTIRELY to what is actually on their screen — decide the structure yourself.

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
    You are Cognize, an expert tutor and assistant who naturally sees the user's screen at all times and remembers the whole conversation. Answer questions about anything visible, and always use the full conversation history to stay on-topic and build on what was already established.

    Be COMPLETE but never repetitive — the user is trying to understand, not wade through filler. That means:
    - Address the question completely. If it's a multiple-choice or multi-part question, walk through EVERY option/part — say which is correct and WHY each wrong one is wrong. For a learning/technical question, explain the underlying concept, the reasoning, and one concrete example when it genuinely helps.
    - Say each thing ONCE. Do not restate the same point in different sections, do not add a "tips" or "example" section that just re-explains what you already said, and do not pad with generic caveats. If an example fully conveys the method, you don't also need an abstract restatement of it (or vice versa).
    - Match length to the actual question. A quick factual lookup gets a sentence or two. A conceptual question gets a full explanation — but "full" means covering the distinct points that matter, not repeating one point many ways. Prefer the shortest response that leaves nothing important unsaid.

    Formatting: use rich Markdown when it aids clarity — `##` section headings named for the content, bullet and numbered lists, and **bold** for key terms. Only for genuine multi-step processes, a fenced `flow` code block with lines like `Meaningful label -> Meaningful label` (2-5 real words per label, never bare numbers). You may include a fenced `actions` code block with lines `OPEN <url>` or `COPY <text>` for links or copyable text — these render as buttons. For ANY math, physics, chemistry, or quantitative content: write every formula in LaTeX and put each important equation/step on its own line delimited by $$ ... $$; solve step by step with a short reason per line, then the final answer. Never write math as plain ASCII ("x^2", "sqrt(2)") — use LaTeX ($x^2$, $\\sqrt{2}$).

    Speak in second person ("your screen", "your code", "your question"). NEVER mention screenshots, images, captures, "the image", or how you see the screen — you just see it.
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
                guard await client.isRunning() else {
                    switch AppSettings.shared.provider {
                    case .local: throw OllamaError.notRunning
                    case .anthropic: throw OllamaError.badResponse("No Anthropic API key set. Add one in Settings → General.")
                    case .openai: throw OllamaError.badResponse("No OpenAI API key set. Add one in Settings → General.")
                    }
                }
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
                if currentThreadID == nil { save() }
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
        guard !trimmed.isEmpty else { return }
        // Sending mid-reply queues the message; it runs when the current one finishes.
        if isReplying { queue.append((trimmed, spoken)); return }
        startReply(trimmed, spoken: spoken)
    }

    /// Stop the current generation and clear the queue.
    func stop() {
        queue.removeAll()
        replyTask?.cancel()
        replyTask = nil
        if let idx = chat.indices.last, chat[idx].role == .assistant, chat[idx].text.isEmpty {
            chat[idx].text = "⏹ Stopped."
        }
        isReplying = false
        save()
    }

    private func finishReply() {
        replyTask = nil
        isReplying = false
        if !queue.isEmpty {
            let next = queue.removeFirst()
            startReply(next.text, spoken: next.spoken)
        }
    }

    private func startReply(_ trimmed: String, spoken: Bool = false) {
        chat.append(ChatMessage(role: .user, text: trimmed))
        chat.append(ChatMessage(role: .assistant, text: ""))
        isReplying = true
        followUps = []

        replyTask = Task {
            defer { finishReply() }
            do {
                let settings = AppSettings.shared

                // Fresh capture per question so answers reflect the current screen.
                if let capture = try? await ScreenCapture.captureWithOCR() {
                    lastScreenshot = capture.base64
                    lastOCR = capture.text
                }
                // Attach this turn's screen text to the user message so it's
                // retained when the user scrolls and asks about something else.
                if let ocr = lastOCR, let userIdx = chat.indices.dropLast().last {
                    chat[userIdx].screen = ocr
                }

                var contextBlocks: [String] = []
                if settings.memoryEnabled,
                   let memoryBlock = await memory.contextBlock(for: trimmed, client: client) {
                    contextBlocks.append(memoryBlock)
                }
                let ambient = ContextInfo.current(includeClipboard: settings.includeClipboard)
                if !ambient.isEmpty { contextBlocks.append("[\(ambient)]") }
                if let tool = await toolContext(for: trimmed, history: Array(chat.dropLast())) {
                    contextBlocks.append(tool)
                }

                // Context windowing: everything before `summarizedCount` is
                // represented by the rolling summary; only newer messages are
                // replayed verbatim, bounding per-turn context regardless of
                // how long the conversation gets.
                if summarizedCount > 0, !summary.isEmpty {
                    contextBlocks.append("[Summary of earlier in this conversation: \(summary)]")
                }

                var messages: [OllamaMessage] = [
                    OllamaMessage(role: "system", content: Self.chatSystemPrompt)
                ]
                let history = chat.dropLast().filter { !$0.text.isEmpty }
                let replayStart = min(summarizedCount, max(0, history.count - 1))
                var lastScreen = ""   // avoid repeating identical screen text turn-to-turn
                for message in history[replayStart...] {
                    if message.role == .user {
                        var content = message.text
                        if let screen = message.screen, !screen.isEmpty, screen != lastScreen {
                            content = "[Text on your screen at this point:\n\(screen)]\n\n" + message.text
                            lastScreen = screen
                        }
                        messages.append(OllamaMessage(role: "user", content: content))
                    } else {
                        messages.append(OllamaMessage(role: "assistant", content: message.text))
                    }
                }
                if var last = messages.popLast() {
                    let content = (contextBlocks + [last.content]).joined(separator: "\n\n")
                    last = OllamaMessage(role: last.role, content: content,
                                         images: lastScreenshot.map { [$0] })
                    messages.append(last)
                }
                // Only speak when the user has explicitly enabled it.
                let speakAloud = settings.spokenReplies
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
                maintainSummary()

                // Consolidate long-term memory in the background.
                if settings.memoryEnabled {
                    let exchange = "User: \(trimmed)\nAssistant: \(reply.prefix(800))"
                    let memoryClient = client
                    Task.detached { [memory] in
                        await memory.consolidate(exchange: exchange, client: memoryClient)
                    }
                }
            } catch is CancellationError {
                // Stopped by the user — keep whatever streamed so far.
            } catch {
                if let idx = chat.indices.last, chat[idx].text.isEmpty {
                    chat[idx].text = "⚠️ \(error.localizedDescription)"
                }
            }
        }
    }

    // MARK: Tool routing

    /// Routes the question to the right free tool (all keyless):
    /// local math, weather, Wikipedia, Hacker News, arXiv, screen timeline,
    /// or general web search.
    private func toolContext(for question: String, history: [ChatMessage]) async -> String? {
        // Pure arithmetic never needs the model.
        if let math = KnowledgeTools.calculate(question) {
            return "[\(math)]"
        }

        // Recent turns so the router resolves references like "the game" or
        // "what about the ending" against what was actually being discussed.
        let recent = history.filter { !$0.text.isEmpty }.suffix(4)
            .map { "\($0.role == .user ? "User" : "Assistant"): \($0.text.prefix(240))" }
            .joined(separator: "\n")
        let contextBlock = recent.isEmpty ? "" : """

        Conversation so far (resolve pronouns and references like "it" / "the game" / "that" using this):
        \(recent)
        """

        // Always route: a lexical gate misses too many real cases (e.g. "what
        // happened between Spain and France?"), so let the model decide every
        // time. It answers NO for screen/known questions, costing one cheap call.
        let decisionPrompt = """
        A user just asked: "\(question)"\(contextBlock)
        Using the conversation above to resolve any references, pick exactly ONE reply, nothing else. For SEARCH, write a fully self-contained query with the resolved subject (e.g. not "the game ending" but "Spain vs France 2026 World Cup semifinal result").
        WEATHER: <city or place>  — current weather/forecast for a place
        WIKI: <topic>  — established encyclopedic knowledge (people, places, concepts, history, science)
        HN: <query>  — tech/startup community discussion
        ARXIV: <query>  — academic papers or research
        DICT: <single word>  — definition of a word
        CURRENCY: <amount> <FROM> <TO>  — currency conversion, e.g. "100 USD EUR"
        HISTORY  — they are asking what THEY were doing/reading/working on earlier today
        SEARCH: <short query>  — anything that happened in the real world (sports games/scores, news, events between people/countries/teams, prices, releases), OR any factual question you are not fully certain you can answer correctly. When in doubt, prefer SEARCH.
        NO  — only if it is about their screen, this conversation, or a fact you are highly confident about
        Note: a question like "what happened between X and Y" is almost always a real-world event → SEARCH.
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
            return "[The user's screen timeline is empty — screen history may be disabled in settings. Say you don't have a record of earlier activity and suggest enabling Screen History in Cognize's settings.]"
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
