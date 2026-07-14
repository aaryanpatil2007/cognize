import Foundation
import NaturalLanguage

/// One long-term memory: a distilled fact about the user or their world.
struct Memory: Codable, Identifiable {
    var id = UUID()
    var text: String
    var category: String        // identity | preference | project | fact
    var created = Date()
    var updated = Date()
    var reinforcements = 0      // times re-confirmed or retrieved
}

/// Long-term memory following the extract → reconcile → retrieve pattern
/// used by systems like mem0 and MemGPT:
///  - after each exchange the model extracts candidate facts
///  - candidates are reconciled against existing memories as ADD / UPDATE /
///    DELETE operations (so facts evolve instead of duplicating)
///  - retrieval scores memories by term overlap, reinforcement, and recency,
///    injecting only the most relevant few into each prompt.
@MainActor
final class MemoryStore {
    private(set) var memories: [Memory] = []
    private let maxMemories = 200

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Cognize", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("memories.json")
    }

    init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let saved = try? JSONDecoder().decode([Memory].self, from: data) {
            memories = saved
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(memories) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
    }

    // MARK: Semantic retrieval

    private static let embedding = NLEmbedding.sentenceEmbedding(for: .english)
    private var vectorCache: [UUID: [Double]] = [:]
    // Minimum cosine similarity to even consider a memory as a candidate.
    private let similarityThreshold = 0.42

    private func vector(_ text: String) -> [Double]? {
        Self.embedding?.vector(for: text)
    }

    private func cosine(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot = 0.0, na = 0.0, nb = 0.0
        for i in 0..<a.count { dot += a[i] * b[i]; na += a[i] * a[i]; nb += b[i] * b[i] }
        return (na > 0 && nb > 0) ? dot / (sqrt(na) * sqrt(nb)) : 0
    }

    /// Candidate memories by semantic (cosine) similarity above threshold.
    /// Falls back to token overlap only if embeddings are unavailable.
    func retrieve(for query: String, limit: Int = 4) -> [Memory] {
        guard !memories.isEmpty else { return [] }

        guard let qv = vector(query) else {
            // Fallback: token overlap.
            let qt = Self.tokens(query)
            return memories
                .map { ($0, Double(qt.intersection(Self.tokens($0.text)).count)) }
                .filter { $0.1 >= 2 }
                .sorted { $0.1 > $1.1 }
                .prefix(limit).map(\.0)
        }

        let scored: [(Memory, Double)] = memories.compactMap { memory in
            let mv: [Double]
            if let cached = vectorCache[memory.id] {
                mv = cached
            } else if let computed = vector(memory.text) {
                vectorCache[memory.id] = computed
                mv = computed
            } else {
                return nil
            }
            return (memory, cosine(qv, mv))
        }

        let top = scored
            .filter { $0.1 >= similarityThreshold }
            .sorted { $0.1 > $1.1 }
            .prefix(limit).map(\.0)
        for memory in top {
            if let idx = memories.firstIndex(where: { $0.id == memory.id }) {
                memories[idx].reinforcements += 1
            }
        }
        if !top.isEmpty { save() }
        return top
    }

    /// Two-stage relevance: semantic shortlist, then an LLM confirmation that
    /// each candidate is actually worth referencing for THIS message. Returns
    /// a context block only for memories that pass both — so unrelated facts
    /// from other conversations never leak in.
    func contextBlock(for query: String, client: OllamaClient) async -> String? {
        let candidates = retrieve(for: query)
        guard !candidates.isEmpty else { return nil }

        let list = candidates.enumerated()
            .map { "\($0.offset): \($0.element.text)" }.joined(separator: "\n")
        let prompt = """
        The user just said: "\(query)"
        Below are facts you remember about them. Reply with the numbers of ONLY the facts that are directly relevant to responding to this specific message. If none are relevant, reply exactly NONE. Reply with just numbers separated by commas, nothing else.
        \(list)
        """
        guard let decision = try? await client.complete(
            messages: [OllamaMessage(role: "user", content: prompt)]) else {
            return nil   // when unsure, inject nothing rather than risk a leak
        }
        if decision.uppercased().contains("NONE") { return nil }
        let picked = decision
            .components(separatedBy: CharacterSet(charactersIn: ", \n"))
            .compactMap { Int($0) }
            .filter { candidates.indices.contains($0) }
        guard !picked.isEmpty else { return nil }

        let lines = picked.map { "- \(candidates[$0].text)" }.joined(separator: "\n")
        return """
        [Relevant things you remember about this user — weave in naturally only \
        if they help; never recite this list or mention "memory"]
        \(lines)
        """
    }

    // MARK: Extraction & reconciliation

    /// Runs after an exchange: asks the model to extract durable facts and
    /// reconcile them against the closest existing memories.
    func consolidate(exchange: String, client: OllamaClient) async {
        // Find memories that might relate, so the model can update instead of duplicate.
        let related = retrieve(for: exchange, limit: 8)
        let existing = related.isEmpty ? "(none)"
            : related.map { "\($0.id.uuidString.prefix(8)): \($0.text)" }.joined(separator: "\n")

        let prompt = """
        You maintain long-term memory about a user. From this exchange, extract durable facts worth remembering across future conversations: who they are, preferences, ongoing projects, important personal facts. Ignore transient details (what's on screen right now, one-off questions, pleasantries).

        Exchange:
        \(exchange.prefix(2000))

        Possibly related existing memories (id: text):
        \(existing)

        Reply with ONLY a JSON object, no other text:
        {"add": [{"text": "...", "category": "identity|preference|project|fact"}],
         "update": [{"id": "8charid", "text": "revised text"}],
         "delete": ["8charid"]}
        Use "update" when new information refines an existing memory; "delete" when one is now wrong. Most exchanges yield 0-2 additions. If nothing is worth remembering: {"add": [], "update": [], "delete": []}
        """

        guard let raw = try? await client.complete(
            messages: [OllamaMessage(role: "user", content: prompt)]) else { return }
        apply(opsJSON: raw)
    }

    private func apply(opsJSON raw: String) {
        // Extract the outermost JSON object leniently.
        guard let start = raw.firstIndex(of: "{"), let end = raw.lastIndex(of: "}"),
              start < end,
              let data = String(raw[start...end]).data(using: .utf8) else { return }

        struct Ops: Codable {
            struct Add: Codable { let text: String; let category: String? }
            struct Update: Codable { let id: String; let text: String }
            let add: [Add]?
            let update: [Update]?
            let delete: [String]?
        }
        guard let ops = try? JSONDecoder().decode(Ops.self, from: data) else { return }

        for del in ops.delete ?? [] {
            memories.removeAll { $0.id.uuidString.lowercased().hasPrefix(del.lowercased()) }
        }
        for up in ops.update ?? [] {
            if let idx = memories.firstIndex(where: {
                $0.id.uuidString.lowercased().hasPrefix(up.id.lowercased())
            }) {
                memories[idx].text = up.text
                memories[idx].updated = Date()
                memories[idx].reinforcements += 1
                vectorCache[memories[idx].id] = nil   // text changed → re-embed
            }
        }
        for add in ops.add ?? [] {
            let text = add.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count > 8 else { continue }
            // Near-duplicate guard: strong token overlap with an existing memory reinforces it instead.
            let newTokens = Self.tokens(text)
            if let dupIdx = memories.firstIndex(where: { existing in
                let existingTokens = Self.tokens(existing.text)
                let inter = Double(newTokens.intersection(existingTokens).count)
                return inter / Double(max(1, min(newTokens.count, existingTokens.count))) > 0.7
            }) {
                memories[dupIdx].reinforcements += 1
                memories[dupIdx].updated = Date()
                continue
            }
            memories.append(Memory(text: text, category: add.category ?? "fact"))
        }

        // Capacity: evict the weakest (old, never-reinforced) memories first.
        if memories.count > maxMemories {
            memories.sort {
                ($0.reinforcements, $0.updated) > ($1.reinforcements, $1.updated)
            }
            memories = Array(memories.prefix(maxMemories))
        }
        save()
    }

    func clear() {
        memories = []
        vectorCache = [:]
        save()
    }

    private static func tokens(_ text: String) -> Set<String> {
        let stop: Set<String> = ["the", "a", "an", "is", "are", "was", "to", "of", "in", "on",
                                 "and", "or", "for", "with", "that", "this", "user", "they",
                                 "their", "them", "it", "at", "be", "has", "have", "i", "my", "me"]
        return Set(text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 2 && !stop.contains($0) })
    }
}
