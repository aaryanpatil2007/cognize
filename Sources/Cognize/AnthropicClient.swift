import Foundation

/// Streaming client for the Anthropic Messages API, with vision (screenshot)
/// input. Shares the OllamaMessage shape so the rest of the app is provider-
/// agnostic. Frontier accuracy + fast streaming when the user supplies a key.
struct AnthropicClient {
    var model: String
    var apiKey: String
    var baseURL = URL(string: "https://api.anthropic.com/v1/messages")!

    func isRunning() async -> Bool { !apiKey.isEmpty }

    func complete(messages: [OllamaMessage]) async throws -> String {
        var out = ""
        try await chat(messages: messages) { out += $0 }
        return out
    }

    func chat(messages: [OllamaMessage], onToken: @escaping (String) -> Void) async throws {
        guard !apiKey.isEmpty else { throw OllamaError.badResponse("No Anthropic API key set.") }

        // Anthropic takes system as a top-level field; split it out of messages.
        let system = messages.filter { $0.role == "system" }.map(\.content).joined(separator: "\n\n")
        let convo = messages.filter { $0.role != "system" }

        // Build content blocks: images (base64) then text, per message.
        func blocks(for m: OllamaMessage) -> [[String: Any]] {
            var b: [[String: Any]] = []
            for img in m.images ?? [] {
                b.append([
                    "type": "image",
                    "source": ["type": "base64", "media_type": "image/jpeg", "data": img],
                ])
            }
            b.append(["type": "text", "text": m.content])
            return b
        }

        let apiMessages = convo.map { m -> [String: Any] in
            ["role": m.role, "content": blocks(for: m)]
        }

        var body: [String: Any] = [
            "model": model,
            "max_tokens": 4096,
            "stream": true,
            "messages": apiMessages,
        ]
        if !system.isEmpty { body["system"] = system }

        var request = URLRequest(url: baseURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.timeoutInterval = 300
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response): (URLSession.AsyncBytes, URLResponse)
        do {
            (bytes, response) = try await URLSession.shared.bytes(for: request)
        } catch {
            throw OllamaError.badResponse(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw OllamaError.badResponse("No response")
        }
        guard http.statusCode == 200 else {
            // Drain the error body for a useful message.
            var detail = "HTTP \(http.statusCode)"
            var raw = ""
            for try await line in bytes.lines { raw += line }
            if let data = raw.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = obj["error"] as? [String: Any],
               let msg = err["message"] as? String {
                detail = msg
            }
            throw OllamaError.badResponse(detail)
        }

        // SSE: lines like `data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"..."}}`
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let data = json.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            if (obj["type"] as? String) == "content_block_delta",
               let delta = obj["delta"] as? [String: Any],
               let text = delta["text"] as? String {
                onToken(text)
            }
        }
    }
}
