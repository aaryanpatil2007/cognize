import AppKit
import SwiftUI

/// A floating, centered quick-ask input (⌥Space). Type a question, press
/// Enter, and the answer streams inline. Questions go through the SHARED
/// CognizeModel, so every spotlight exchange is saved into the current
/// thread — open the full panel and the conversation is right there.
@MainActor
final class SpotlightController {
    private var panel: NSPanel?
    private let model: CognizeModel
    private let openPanel: () -> Void

    init(model: CognizeModel, openPanel: @escaping () -> Void) {
        self.model = model
        self.openPanel = openPanel
    }

    var isOpen: Bool { panel != nil }

    func toggle() {
        isOpen ? close() : open()
    }

    func open() {
        guard panel == nil else { return }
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
        panel.contentView = NSHostingView(rootView: SpotlightView(
            model: model,
            onClose: { [weak self] in self?.close() },
            onContinue: { [weak self] in self?.continueInPanel() }))
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.panel = panel
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }

    /// Smoothly hand off to the full panel — the thread already holds the
    /// exchange, so expanding just reveals it.
    private func continueInPanel() {
        close()
        openPanel()
    }
}

struct SpotlightView: View {
    @ObservedObject var model: CognizeModel
    let onClose: () -> Void
    let onContinue: () -> Void
    @State private var draft = ""
    @State private var askedThisSession = false
    @FocusState private var focused: Bool

    /// Only show an answer for a question asked in THIS spotlight session, so
    /// reopening the spotlight starts blank (the thread still keeps history).
    private var latestAnswer: String? {
        guard askedThisSession, let last = model.chat.last, last.role == .assistant else { return nil }
        return last.text
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "sparkle")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.accent)
                TextField("Ask Cognize anything…", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .focused($focused)
                    .onSubmit(submit)
                if model.isReplying {
                    ProgressView().controlSize(.small)
                }
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(HoverButtonStyle())
                .help("Close (Esc)")
            }
            .padding(.horizontal, 16)
            .frame(height: 56)

            if let answer = latestAnswer, !answer.isEmpty {
                Divider().overlay(Theme.border)
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Markdown.parse(answer)) { block in
                            BlockView(block: block)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 300)

                Divider().overlay(Theme.border)
                HStack {
                    if !model.followUps.isEmpty && !model.isReplying {
                        ForEach(model.followUps.prefix(2), id: \.self) { chip in
                            FollowUpChip(text: chip) { askedThisSession = true; model.send(chip) }
                        }
                    }
                    Spacer()
                    Button(action: onContinue) {
                        HStack(spacing: 5) {
                            Text("Continue in Cognize")
                            Image(systemName: "arrow.up.right")
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(PressScaleStyle())
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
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

    private func submit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        askedThisSession = true
        model.send(text)
    }
}
