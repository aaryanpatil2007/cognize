import Foundation

/// Streaming client for the OpenAI Chat Completions API with vision input.
struct OpenAIClient {
    var model: String
    var apiKey: String
    var baseURL = URL(string: "https://api.openai.com/v1/chat/completions")!

    func isRunning() async -> Bool { !apiKey.isEmpty }

    func complete(messages: [OllamaMessage]) async throws -> String {
        var out = ""
        try await chat(messages: messages) { out += $0 }
        return out
    }

    func chat(messages: [OllamaMessage], onToken: @escaping (String) -> Void) async throws {
        guard !apiKey.isEmpty else { throw OllamaError.badResponse("No OpenAI API key set.") }

        func content(for m: OllamaMessage) -> Any {
            guard let imgs = m.images, !imgs.isEmpty else { return m.content }
            var parts: [[String: Any]] = imgs.map {
                ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\($0)"]]
            }
            parts.append(["type": "text", "text": m.content])
            return parts
        }

        let apiMessages = messages.map { m -> [String: Any] in
            ["role": m.role, "content": content(for: m)]
        }

        let body: [String: Any] = [
            "model": model, "stream": true, "max_tokens": 2048, "messages": apiMessages,
        ]

        var request = URLRequest(url: baseURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 300
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            var detail = "HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)"
            var raw = ""
            for try await line in bytes.lines { raw += line }
            if let data = raw.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = obj["error"] as? [String: Any],
               let msg = err["message"] as? String { detail = msg }
            throw OllamaError.badResponse(detail)
        }

        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if json == "[DONE]" { break }
            guard let data = json.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = obj["choices"] as? [[String: Any]],
                  let delta = choices.first?["delta"] as? [String: Any],
                  let text = delta["content"] as? String else { continue }
            onToken(text)
        }
    }
}

/// Provider-agnostic wrapper. The rest of the app calls `chat`/`complete`/
/// `isRunning` without caring which backend is configured.
enum LLMProvider: String, CaseIterable, Codable {
    case local, anthropic, openai
    var label: String {
        switch self {
        case .local: return "Local (Ollama) — private & free"
        case .anthropic: return "Anthropic (API key)"
        case .openai: return "OpenAI (API key)"
        }
    }
    /// Suggested vision-capable models per provider.
    var models: [String] {
        switch self {
        case .local: return ["qwen2.5vl:7b", "qwen2.5vl:32b", "llama3.2-vision:11b", "gemma3:27b"]
        case .anthropic: return ["claude-sonnet-5", "claude-haiku-4-5", "claude-opus-4-8", "claude-fable-5"]
        case .openai: return ["gpt-4o", "gpt-4o-mini", "gpt-4.1"]
        }
    }
}

/// Unified client the model uses; dispatches to the configured provider.
struct LLMClient {
    let provider: LLMProvider
    let model: String
    let apiKey: String

    @MainActor
    init() {
        let s = AppSettings.shared
        provider = s.provider
        switch s.provider {
        case .local: model = s.ollamaModel; apiKey = ""
        case .anthropic: model = s.anthropicModel; apiKey = s.anthropicKey
        case .openai: model = s.openaiModel; apiKey = s.openaiKey
        }
    }

    func isRunning() async -> Bool {
        switch provider {
        case .local: return await OllamaClient(model: model).isRunning()
        case .anthropic: return await AnthropicClient(model: model, apiKey: apiKey).isRunning()
        case .openai: return await OpenAIClient(model: model, apiKey: apiKey).isRunning()
        }
    }

    func complete(messages: [OllamaMessage]) async throws -> String {
        switch provider {
        case .local: return try await OllamaClient(model: model).complete(messages: messages)
        case .anthropic: return try await AnthropicClient(model: model, apiKey: apiKey).complete(messages: messages)
        case .openai: return try await OpenAIClient(model: model, apiKey: apiKey).complete(messages: messages)
        }
    }

    func chat(messages: [OllamaMessage], onToken: @escaping (String) -> Void) async throws {
        switch provider {
        case .local: try await OllamaClient(model: model).chat(messages: messages, onToken: onToken)
        case .anthropic: try await AnthropicClient(model: model, apiKey: apiKey).chat(messages: messages, onToken: onToken)
        case .openai: try await OpenAIClient(model: model, apiKey: apiKey).chat(messages: messages, onToken: onToken)
        }
    }
}
