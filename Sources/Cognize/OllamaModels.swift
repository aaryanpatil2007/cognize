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
    @Published var engineReachable = true    // is the Ollama server up?
    @Published var settingUp = false
    @Published var setupLog = ""

    private let base = URL(string: "http://localhost:11434")!

    /// Is the Ollama server responding at all?
    func checkEngine() async {
        var req = URLRequest(url: base.appendingPathComponent("api/tags"))
        req.timeoutInterval = 2
        engineReachable = (try? await URLSession.shared.data(for: req)) != nil
    }

    /// One-tap: install Ollama (Homebrew or official installer) and start it.
    /// Lets a user who installed the app directly get to zero-setup.
    func setupEngine() async {
        guard !settingUp else { return }
        settingUp = true
        setupLog = "Setting up the local AI engine…"

        let script = """
        if ! command -v ollama >/dev/null 2>&1; then
          if command -v brew >/dev/null 2>&1; then brew install ollama; \
          else curl -fsSL https://ollama.com/install.sh | sh; fi
        fi
        (brew services start ollama >/dev/null 2>&1 || (nohup ollama serve >/dev/null 2>&1 &))
        """
        await runShell(script)

        // Give the server a moment, then re-check.
        for _ in 0..<10 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            await checkEngine()
            if engineReachable { break }
        }
        setupLog = engineReachable ? "Local AI engine is ready."
                                   : "Couldn't start Ollama automatically. Install it from ollama.com, then reopen this."
        settingUp = false
        await refresh()
    }

    private func runShell(_ script: String) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async {
                let task = Process()
                task.launchPath = "/bin/zsh"
                task.arguments = ["-lc", script]   // login shell picks up Homebrew PATH
                try? task.run()
                task.waitUntilExit()
                cont.resume()
            }
        }
    }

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
