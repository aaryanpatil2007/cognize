import Foundation

struct SearchResult {
    let title: String
    let snippet: String
    let url: String
}

/// Minimal web search via DuckDuckGo's HTML endpoint — no API key needed.
enum WebSearch {
    static func search(_ query: String, count: Int = 5) async -> [SearchResult] {
        var components = URLComponents(string: "https://html.duckduckgo.com/html/")!
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        var request = URLRequest(url: components.url!)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36",
                         forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10

        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let html = String(data: data, encoding: .utf8) else { return [] }

        return parse(html: html, count: count)
    }

    private static func parse(html: String, count: Int) -> [SearchResult] {
        var results: [SearchResult] = []
        let linkPattern = #"<a[^>]*class="result__a"[^>]*href="([^"]*)"[^>]*>(.*?)</a>"#
        let snippetPattern = #"<a[^>]*class="result__snippet"[^>]*>(.*?)</a>"#

        let links = matches(of: linkPattern, in: html)
        let snippets = matches(of: snippetPattern, in: html)

        for (index, link) in links.prefix(count).enumerated() {
            let rawURL = link[0]
            let title = strip(link[1])
            let snippet = index < snippets.count ? strip(snippets[index][0]) : ""
            // DDG wraps URLs as //duckduckgo.com/l/?uddg=<encoded>
            var url = rawURL
            if let range = rawURL.range(of: "uddg="),
               let decoded = String(rawURL[range.upperBound...])
                    .components(separatedBy: "&").first?
                    .removingPercentEncoding {
                url = decoded
            }
            if !title.isEmpty {
                results.append(SearchResult(title: title, snippet: snippet, url: url))
            }
        }
        return results
    }

    /// Fetches a page and returns its readable text (tags stripped), capped.
    static func pageText(_ urlString: String, maxChars: Int = 1600) async -> String? {
        guard let url = URL(string: urlString), url.scheme?.hasPrefix("http") == true else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36",
                         forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 8
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              var html = String(data: data, encoding: .utf8) else { return nil }
        for tag in ["script", "style", "nav", "header", "footer", "svg"] {
            html = html.replacingOccurrences(of: "<\(tag)[^>]*>[\\s\\S]*?</\(tag)>",
                                             with: " ", options: .regularExpression)
        }
        let text = strip(html)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        guard text.count > 100 else { return nil }
        return String(text.prefix(maxChars))
    }

    private static func matches(of pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern,
                                                   options: [.dotMatchesLineSeparators]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).map { match in
            (1..<match.numberOfRanges).compactMap { i in
                Range(match.range(at: i), in: text).map { String(text[$0]) }
            }
        }
    }

    private static func strip(_ html: String) -> String {
        html.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
