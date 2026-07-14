import Foundation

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
            .appendingPathComponent("Glance", isDirectory: true)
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

    // MARK: Retrieval

    /// Top-k memories relevant to the query, scored by token overlap +
    /// reinforcement + recency. Retrieved memories are reinforced.
    func retrieve(for query: String, limit: Int = 6) -> [Memory] {
        guard !memories.isEmpty else { return [] }
        let queryTokens = Self.tokens(query)
        let now = Date()

        let scored: [(Memory, Double)] = memories.map { memory in
            let memTokens = Self.tokens(memory.text)
            let overlap = Double(queryTokens.intersection(memTokens).count)
            let reinforcement = min(2.0, Double(memory.reinforcements) * 0.25)
            let ageDays = now.timeIntervalSince(memory.updated) / 86_400
            let recency = max(0, 1.5 - ageDays / 30)     // fades over ~45 days
            // Identity/preference memories are almost always relevant.
            let base = (memory.category == "identity" || memory.category == "preference") ? 1.0 : 0
            return (memory, overlap * 2 + reinforcement + recency + base)
        }

        let top = scored.sorted { $0.1 > $1.1 }.prefix(limit).filter { $0.1 > 0.8 }.map(\.0)
        for memory in top {
            if let idx = memories.firstIndex(where: { $0.id == memory.id }) {
                memories[idx].reinforcements += 1
            }
        }
        save()
        return top
    }

    func contextBlock(for query: String) -> String? {
        let relevant = retrieve(for: query)
        guard !relevant.isEmpty else { return nil }
        let lines = relevant.map { "- \($0.text)" }.joined(separator: "\n")
        return """
        [Things you remember about this user from past conversations — use them \
        naturally when relevant; never recite this list or mention "memory"]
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
