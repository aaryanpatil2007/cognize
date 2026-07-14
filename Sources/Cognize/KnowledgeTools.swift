import Foundation

/// Free, keyless knowledge tools: Wikipedia, Hacker News, arXiv, and a
/// local calculator. Each returns a context block for the model, or nil.
enum KnowledgeTools {

    // MARK: Wikipedia

    static func wikipedia(_ topic: String) async -> String? {
        // Search for the best-matching page, then fetch its summary.
        var search = URLComponents(string: "https://en.wikipedia.org/w/rest.php/v1/search/title")!
        search.queryItems = [.init(name: "q", value: topic), .init(name: "limit", value: "1")]
        struct SearchResponse: Codable {
            struct Page: Codable { let key: String }
            let pages: [Page]
        }
        guard let (searchData, _) = try? await URLSession.shared.data(from: search.url!),
              let found = try? JSONDecoder().decode(SearchResponse.self, from: searchData),
              let key = found.pages.first?.key else { return nil }

        let summaryURL = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(key)")!
        struct Summary: Codable {
            let title: String
            let extract: String
        }
        guard let (data, _) = try? await URLSession.shared.data(from: summaryURL),
              let summary = try? JSONDecoder().decode(Summary.self, from: data),
              !summary.extract.isEmpty else { return nil }
        return "Wikipedia — \(summary.title): \(summary.extract)"
    }

    // MARK: Hacker News (Algolia API)

    static func hackerNews(_ query: String) async -> String? {
        var components = URLComponents(string: "https://hn.algolia.com/api/v1/search")!
        components.queryItems = [.init(name: "query", value: query),
                                 .init(name: "hitsPerPage", value: "5")]
        struct Response: Codable {
            struct Hit: Codable {
                let title: String?
                let url: String?
                let points: Int?
                let num_comments: Int?
            }
            let hits: [Hit]
        }
        guard let (data, _) = try? await URLSession.shared.data(from: components.url!),
              let response = try? JSONDecoder().decode(Response.self, from: data),
              !response.hits.isEmpty else { return nil }
        let lines = response.hits.compactMap { hit -> String? in
            guard let title = hit.title else { return nil }
            return "- \(title) (\(hit.points ?? 0) points, \(hit.num_comments ?? 0) comments)\(hit.url.map { " [\($0)]" } ?? "")"
        }
        return lines.isEmpty ? nil : "Hacker News results for \"\(query)\":\n" + lines.joined(separator: "\n")
    }

    // MARK: arXiv

    static func arxiv(_ query: String) async -> String? {
        var components = URLComponents(string: "https://export.arxiv.org/api/query")!
        components.queryItems = [.init(name: "search_query", value: "all:\(query)"),
                                 .init(name: "max_results", value: "3")]
        guard let (data, _) = try? await URLSession.shared.data(from: components.url!),
              let xml = String(data: data, encoding: .utf8) else { return nil }

        let titles = captures(#"<title>(.*?)</title>"#, in: xml).dropFirst() // first <title> is the feed's
        let summaries = captures(#"<summary>([\s\S]*?)</summary>"#, in: xml)
        guard !titles.isEmpty else { return nil }

        let entries = titles.enumerated().map { i, title -> String in
            let summary = i < summaries.count
                ? String(summaries[i].replacingOccurrences(of: "\n", with: " ").prefix(240))
                : ""
            return "- \(title.trimmingCharacters(in: .whitespacesAndNewlines)): \(summary)"
        }
        return "arXiv papers for \"\(query)\":\n" + entries.joined(separator: "\n")
    }

    private static func captures(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern,
                                                   options: [.dotMatchesLineSeparators]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    // MARK: Dictionary (dictionaryapi.dev — free, keyless)

    static func dictionary(_ word: String) async -> String? {
        let term = word.trimmingCharacters(in: .whitespaces)
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? word
        let url = URL(string: "https://api.dictionaryapi.dev/api/v2/entries/en/\(term)")!
        struct Entry: Codable {
            struct Meaning: Codable {
                struct Def: Codable { let definition: String }
                let partOfSpeech: String
                let definitions: [Def]
            }
            let word: String
            let phonetic: String?
            let meanings: [Meaning]
        }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let entries = try? JSONDecoder().decode([Entry].self, from: data),
              let entry = entries.first else { return nil }
        let senses = entry.meanings.prefix(3).map { meaning -> String in
            let def = meaning.definitions.first?.definition ?? ""
            return "(\(meaning.partOfSpeech)) \(def)"
        }.joined(separator: "; ")
        let phonetic = entry.phonetic.map { " \($0)" } ?? ""
        return "Dictionary — \(entry.word)\(phonetic): \(senses)"
    }

    // MARK: Currency conversion (open.er-api.com — free, keyless)

    static func currency(amount: Double, from: String, to: String) async -> String? {
        let base = from.uppercased(), target = to.uppercased()
        let url = URL(string: "https://open.er-api.com/v6/latest/\(base)")!
        struct Response: Codable { let rates: [String: Double]? }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(Response.self, from: data),
              let rate = response.rates?[target] else { return nil }
        let converted = amount * rate
        return "Currency: \(String(format: "%g", amount)) \(base) = \(String(format: "%.2f", converted)) \(target) (rate \(String(format: "%.4f", rate)))."
    }

    // MARK: Local calculator

    /// Evaluates pure arithmetic locally — small models flub math.
    static func calculate(_ question: String) -> String? {
        let allowed = CharacterSet(charactersIn: "0123456789.+-*/()% ")
        let candidate = question
            .replacingOccurrences(of: "what is", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "calculate", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "x", with: "*")
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "?", with: "")
            .replacingOccurrences(of: "=", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard candidate.count >= 3,
              candidate.range(of: #"[+*/]{2,}|-{3,}"#, options: .regularExpression) == nil,
              candidate.filter({ $0 == "(" }).count == candidate.filter({ $0 == ")" }).count,
              candidate.rangeOfCharacter(from: CharacterSet(charactersIn: "+-*/")) != nil,
              candidate.rangeOfCharacter(from: .decimalDigits) != nil,
              candidate.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }

        let expression = NSExpression(format: candidate)
        guard let value = (try? expression.expressionValue(with: nil, context: nil)) as? NSNumber else {
            return nil
        }
        let formatted = value.doubleValue == value.doubleValue.rounded()
            ? String(Int(value.doubleValue)) : String(format: "%.6g", value.doubleValue)
        return "Exact computed result of \(candidate) = \(formatted). State this result confidently."
    }
}
