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

    func open(detached: Bool = false) {
        guard panel == nil else { return }
        // Detaching an existing thread opens a taller reading canvas.
        let size = NSSize(width: 620, height: detached ? 480 : 88)
        let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let frame = NSRect(x: screen.midX - size.width / 2,
                           y: screen.midY + (detached ? 20 : 120),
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
            detached: detached,
            onClose: { [weak self] in self?.close() },
            onContinue: { [weak self] in self?.continueInPanel() },
            onResizeBegin: { [weak self] in self?.beginResize() },
            onResize: { [weak self] t in self?.resize(by: t) },
            onFirstAnswer: { [weak self] in self?.growForAnswer() }))
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
        DispatchQueue.main.async { panel.makeKey() }
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }

    // MARK: Resize (diagonal grip)

    private var resizeStart = NSRect.zero
    private func beginResize() { resizeStart = panel?.frame ?? .zero }

    /// Drag translation in view coords (x right, y down). Grows down-right,
    /// keeping the top-left corner anchored.
    private func resize(by t: CGSize) {
        guard let panel else { return }
        let minW: CGFloat = 420, minH: CGFloat = 120
        let newW = max(minW, resizeStart.width + t.width)
        let newH = max(minH, resizeStart.height + t.height)
        let topLeftY = resizeStart.origin.y + resizeStart.height
        panel.setFrame(NSRect(x: resizeStart.origin.x, y: topLeftY - newH,
                              width: newW, height: newH), display: true)
    }

    /// The first time an answer appears, grow the compact input box into a
    /// readable panel (the user can then resize freely).
    private func growForAnswer() {
        guard let panel, panel.frame.height < 200 else { return }
        let f = panel.frame
        let newH: CGFloat = 460
        panel.setFrame(NSRect(x: f.origin.x, y: f.origin.y + f.height - newH,
                              width: f.width, height: newH), display: true, animate: true)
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
    var detached = false
    let onClose: () -> Void
    let onContinue: () -> Void
    var onResizeBegin: () -> Void = {}
    var onResize: (CGSize) -> Void = { _ in }
    var onFirstAnswer: () -> Void = {}
    @State private var draft = ""
    @State private var askedThisSession = false
    @State private var startedSession = false
    @State private var grewOnce = false
    @State private var resizing = false
    @FocusState private var focused: Bool

    /// Show the running conversation once this session has asked something —
    /// or immediately when detached from the panel (it carries the thread).
    private var showConversation: Bool { detached || askedThisSession }
    private var hasContent: Bool {
        model.chat.contains { !$0.text.isEmpty } || (detached && !model.analysis.isEmpty)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                LogoMark(size: 24)
                    .handCard(fill: Theme.postit, shadow: 3, radii: .small, padding: 6)
                TextField(detached ? "continue the conversation…" : "ask me anything…", text: $draft)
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

            if showConversation && hasContent {
                dashedDivider
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if detached && !model.analysis.isEmpty {
                                AnalysisView(markdown: model.analysis, isLoading: model.isAnalyzing)
                            }
                            ForEach(model.chat) { message in
                                ThreadMessageView(message: message)
                            }
                            Color.clear.frame(height: 1).id("spot-bottom")
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: .infinity)   // fills the resizable panel
                    .onChange(of: model.chat.last?.text) { proxy.scrollTo("spot-bottom", anchor: .bottom) }
                }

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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PaperBackground().clipShape(wobblyShape(.card)))
        .overlay(wobblyShape(.card).strokeBorder(Theme.line, lineWidth: 1.2))
        .overlay(alignment: .bottomTrailing) {
            if showConversation && hasContent { resizeGrip }
        }
        .shadow(color: Color.black.opacity(0.12), radius: 20, x: 0, y: 8)
        .padding(10)
        .onAppear {
            if detached { askedThisSession = true; startedSession = true }
        }
        .onChange(of: model.chat.count) { _ in
            if !detached && showConversation && hasContent && !grewOnce {
                grewOnce = true; onFirstAnswer()
            }
        }
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true } }
        .onExitCommand(perform: onClose)
    }

    /// Diagonal resize handle at the bottom-right corner.
    private var resizeGrip: some View {
        Image(systemName: "arrow.down.right")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(Theme.textSecondary)
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
            .padding(6)
            .onHover { inside in if inside { NSCursor.crosshair.set() } else if !resizing { NSCursor.arrow.set() } }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { v in
                        if !resizing { resizing = true; onResizeBegin() }
                        onResize(v.translation)
                    }
                    .onEnded { _ in resizing = false; NSCursor.arrow.set() }
            )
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
