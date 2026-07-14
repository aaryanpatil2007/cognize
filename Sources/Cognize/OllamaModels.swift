import Foundation

/// Manages the local Ollama model library: which models are installed, and
/// pulling a model on demand with live progress. Lets the dashboard download
/// a model behind the scenes the moment the user selects it.
@MainActor
final class OllamaModels: ObservableObject {
    @Published var installed: Set<String> = []
    @Published var pulling: String?          // model currently downloading
    @Published var progress: Double = 0      // 0…1
    @Published var statusText = ""

    private let base = URL(string: "http://localhost:11434")!

    func refresh() async {
        var req = URLRequest(url: base.appendingPathComponent("api/tags"))
        req.timeoutInterval = 3
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = obj["models"] as? [[String: Any]] else { return }
        installed = Set(models.compactMap { $0["name"] as? String }
            + models.compactMap { $0["model"] as? String })
    }

    func isInstalled(_ model: String) -> Bool {
        installed.contains(model) || installed.contains { $0.hasPrefix(model + ":") }
            || installed.contains(where: { model.hasPrefix($0) })
    }

    /// Streams `POST /api/pull`, updating progress. Safe to call if already installed.
    func pull(_ model: String) async {
        guard pulling == nil else { return }
        pulling = model
        progress = 0
        statusText = "Starting…"

        var req = URLRequest(url: base.appendingPathComponent("api/pull"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 3600
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["name": model, "stream": true])

        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                statusText = "Couldn't reach Ollama — is it running?"
                pulling = nil
                return
            }
            for try await line in bytes.lines {
                guard let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                if let status = obj["status"] as? String { statusText = status }
                if let completed = obj["completed"] as? Double,
                   let total = obj["total"] as? Double, total > 0 {
                    progress = completed / total
                }
                if let err = obj["error"] as? String {
                    statusText = "Error: \(err)"
                    pulling = nil
                    return
                }
            }
            statusText = "Ready"
            await refresh()
        } catch {
            statusText = "Download failed: \(error.localizedDescription)"
        }
        pulling = nil
    }
}
