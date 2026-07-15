import Foundation

struct OllamaMessage: Codable {
    let role: String
    let content: String
    var images: [String]? = nil
}

enum OllamaError: LocalizedError {
    case notRunning
    case badResponse(String)

    var errorDescription: String? {
        switch self {
        case .notRunning:
            return "Ollama isn't running at localhost:11434."
        case .badResponse(let detail):
            return "Ollama error: \(detail)"
        }
    }
}

/// Minimal streaming client for Ollama's /api/chat endpoint.
struct OllamaClient {
    var model = "qwen2.5vl:7b"
    var baseURL = URL(string: "http://localhost:11434")!

    func isRunning() async -> Bool {
        var request = URLRequest(url: baseURL.appendingPathComponent("api/tags"))
        request.timeoutInterval = 2
        return (try? await URLSession.shared.data(for: request)) != nil
    }

    /// Non-streaming convenience: returns the full completion as a string.
    func complete(messages: [OllamaMessage]) async throws -> String {
        var out = ""
        try await chat(messages: messages) { out += $0 }
        return out
    }

    /// Streams assistant tokens; calls `onToken` for each chunk.
    func chat(messages: [OllamaMessage], onToken: @escaping (String) -> Void) async throws {
        var request = URLRequest(url: baseURL.appendingPathComponent("api/chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 300

        struct Body: Codable {
            let model: String
            let messages: [OllamaMessage]
            let stream: Bool
            let options: [String: Int]
        }
        request.httpBody = try JSONEncoder().encode(
            Body(model: model, messages: messages, stream: true,
                 options: ["num_ctx": 24576, "num_predict": 4096])
        )

        let (bytes, response): (URLSession.AsyncBytes, URLResponse)
        do {
            (bytes, response) = try await URLSession.shared.bytes(for: request)
        } catch {
            throw OllamaError.notRunning
        }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw OllamaError.badResponse("HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
        }

        struct Chunk: Codable {
            struct Msg: Codable { let content: String }
            let message: Msg?
            let error: String?
        }
        for try await line in bytes.lines {
            guard let data = line.data(using: .utf8),
                  let chunk = try? JSONDecoder().decode(Chunk.self, from: data) else { continue }
            if let error = chunk.error { throw OllamaError.badResponse(error) }
            if let token = chunk.message?.content, !token.isEmpty { onToken(token) }
        }
    }
}
