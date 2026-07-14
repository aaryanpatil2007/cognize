import AppKit
import SwiftUI

/// A floating, centered quick-ask input (⌥Space). Type a question, press
/// Enter, and the answer streams inline right there — no full panel needed.
@MainActor
final class SpotlightController {
    private var panel: NSPanel?
    private let model = SpotlightModel()

    func toggle() {
        if panel != nil { close() } else { open() }
    }

    private func open() {
        let size = NSSize(width: 620, height: 88)
        let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let frame = NSRect(x: screen.midX - size.width / 2,
                           y: screen.midY + 120,
                           width: size.width, height: size.height)
        let panel = KeyablePanel(contentRect: frame,
                                 styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                                 backing: .buffered, defer: false)
        panel.level = .modalPanel
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: SpotlightView(model: model, onClose: { [weak self] in self?.close() }))
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.panel = panel
        model.reset()
    }

    private func close() {
        model.cancel()
        panel?.orderOut(nil)
        panel = nil
    }
}

@MainActor
final class SpotlightModel: ObservableObject {
    @Published var answer = ""
    @Published var isAnswering = false
    private var task: Task<Void, Never>?
    private var client: OllamaClient { OllamaClient(model: AppSettings.shared.ollamaModel) }
    private let memory = MemoryStore()

    func reset() {
        task?.cancel()
        answer = ""
        isAnswering = false
    }

    func cancel() {
        task?.cancel()
    }

    func ask(_ question: String) {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        task?.cancel()
        answer = ""
        isAnswering = true

        task = Task {
            defer { isAnswering = false }
            guard await client.isRunning() else {
                answer = "Ollama isn't running."
                return
            }
            // Local math shortcut.
            if let math = KnowledgeTools.calculate(trimmed),
               let value = math.range(of: "= ").map({ String(math[$0.upperBound...]) }) {
                answer = value.replacingOccurrences(of: ". State this result confidently.", with: "")
                return
            }

            let shot = try? await ScreenCapture.captureWithOCR()
            var content = trimmed
            if AppSettings.shared.memoryEnabled, let mem = memory.contextBlock(for: trimmed) {
                content = mem + "\n\n" + content
            }
            if let ocr = shot?.text {
                content = "[Text on screen:\n\(ocr)]\n\n" + content
            }
            let messages = [
                OllamaMessage(role: "system", content: GlanceModel.chatSystemPrompt),
                OllamaMessage(role: "user", content: content, images: shot.map { [$0.base64] })
            ]
            do {
                try await client.chat(messages: messages) { token in
                    Task { @MainActor in self.answer += token }
                }
            } catch {
                if answer.isEmpty { answer = "⚠️ \(error.localizedDescription)" }
            }
        }
    }
}

struct SpotlightView: View {
    @ObservedObject var model: SpotlightModel
    let onClose: () -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "sparkle")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.accent)
                TextField("Ask Glance anything…", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .focused($focused)
                    .onSubmit { model.ask(draft) }
                if model.isAnswering {
                    ProgressView().controlSize(.small)
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 56)

            if !model.answer.isEmpty {
                Divider().overlay(Theme.border)
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Markdown.parse(model.answer)) { block in
                            BlockView(block: block)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 320)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: Theme.hairline))
                .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
        )
        .frame(width: 620)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true } }
        .onExitCommand(perform: onClose)
    }
}
