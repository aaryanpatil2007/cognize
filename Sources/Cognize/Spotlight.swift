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
        panel.isMovableByWindowBackground = true   // drag it anywhere on screen
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: SpotlightView(
            model: model,
            onClose: { [weak self] in self?.close() },
            onContinue: { [weak self] in self?.continueInPanel() }))
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
        DispatchQueue.main.async { panel.makeKey() }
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
    @State private var startedSession = false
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
                LogoMark(size: 24)
                    .handCard(fill: Theme.postit, shadow: 3, radii: .small, padding: 6)
                TextField("ask me anything…", text: $draft)
                    .textFieldStyle(.plain)
                    .font(Theme.hand(22))
                    .foregroundStyle(Theme.ink)
                    .focused($focused)
                    .onSubmit(submit)
                if model.isReplying {
                    ProgressView().controlSize(.small).tint(Theme.accent)
                }
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(HoverButtonStyle())
                .help("Close (Esc)")
            }
            .padding(.horizontal, 18)
            .frame(height: 62)

            if let answer = latestAnswer, !answer.isEmpty {
                dashedDivider
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Markdown.parse(answer)) { block in
                            BlockView(block: block)
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 300)

                dashedDivider
                HStack {
                    if !model.followUps.isEmpty && !model.isReplying {
                        ForEach(model.followUps.prefix(2), id: \.self) { chip in
                            FollowUpChip(text: chip) { ask(chip) }
                        }
                    }
                    Spacer()
                    Button(action: onContinue) {
                        HStack(spacing: 5) {
                            Text("open in cognize")
                            Image(systemName: "arrow.up.right")
                        }
                        .font(Theme.heading(13))
                        .foregroundStyle(Theme.blue)
                    }
                    .buttonStyle(PressScaleStyle())
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
            }
        }
        .background(PaperBackground().clipShape(wobblyShape(.card)))
        .overlay(wobblyShape(.card).strokeBorder(Theme.line, lineWidth: 1.2))
        .shadow(color: Color.black.opacity(0.12), radius: 20, x: 0, y: 8)
        .frame(width: 620)
        .fixedSize(horizontal: false, vertical: true)
        .padding(10)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true } }
        .onExitCommand(perform: onClose)
    }

    private var dashedDivider: some View {
        Rectangle()
            .fill(Theme.line)
            .frame(height: 1.5)
            .overlay(
                GeometryReader { geo in
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: 1)); p.addLine(to: CGPoint(x: geo.size.width, y: 1))
                    }
                    .stroke(Theme.bg, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                }
            )
            .padding(.horizontal, 12)
    }

    private func submit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        ask(text)
    }

    /// Every question in one spotlight session appends to the same thread
    /// (continuous context). The first question of a fresh session starts a
    /// new thread, so reopening the spotlight begins a new conversation.
    private func ask(_ text: String) {
        if !startedSession { model.newBlankThread(); startedSession = true }
        askedThisSession = true
        model.send(text)
    }
}
