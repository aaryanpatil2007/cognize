import SwiftUI

// MARK: - Root

struct RootView: View {
    @ObservedObject var model: CognizeModel

    var body: some View {
        Group {
            if model.isExpanded {
                SidebarView(model: model)
            } else {
                EdgeButton(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Collapsed edge button (small, vertically centered)

struct EdgeButton: View {
    @ObservedObject var model: CognizeModel
    @State private var hovering = false

    var body: some View {
        let onRight = model.side == .right
        Image(systemName: onRight ? "chevron.left" : "chevron.right")
            .font(.system(size: 11, weight: .black))
            .foregroundStyle(hovering ? Color.white : Theme.ink)
            .offset(x: hovering ? (onRight ? -2 : 2) : 0)
            .frame(width: 26, height: 54)
            .background(wobblyShape(.small).fill(hovering ? Theme.accent : Theme.postit))
            .overlay(wobblyShape(.small).strokeBorder(Theme.ink, lineWidth: 2.5))
            .background(wobblyShape(.small).fill(Theme.ink)
                .offset(x: onRight ? -3 : 3, y: 3))
            .rotationEffect(.degrees(hovering ? (onRight ? -4 : 4) : 0))
            .animation(.easeOut(duration: 0.12), value: hovering)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: onRight ? .trailing : .leading)
            .padding(onRight ? .trailing : .leading, 4)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture { model.onToggle?() }
            .help("Open Cognize (⌥⌘G) — drag to reposition")
    }
}

// MARK: - Expanded sidebar

struct SidebarView: View {
    @ObservedObject var model: CognizeModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.border)
            if model.showThreads {
                ThreadListView(model: model)
            } else if model.showSettings {
                SettingsView(model: model)
            } else {
                threadScroll
                Divider().overlay(Theme.border)
                ChatInputBar(model: model)
            }
        }
        .background(PaperBackground())
        .overlay(
            Rectangle().fill(Theme.ink).frame(width: 3),
            alignment: model.side == .right ? .leading : .trailing
        )
    }

    private var threadScroll: some View {
        Group {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let error = model.errorMessage {
                            ErrorCard(message: error) { model.beginAnalysis() }
                        } else {
                            AnalysisView(markdown: model.analysis, isLoading: model.isAnalyzing)
                        }
                        ForEach(model.chat) { message in
                            if message.role == .user {
                                WavyDivider()
                                    .transition(.opacity)
                            }
                            ThreadMessageView(message: message)
                                .transition(.opacity)
                        }
                        Color.clear.frame(height: 1).id("thread-bottom")
                    }
                    .padding(16)
                    .animation(.easeOut(duration: 0.3), value: model.chat.count)
                }
                .background(PaperBackground())
                .onChange(of: model.chat.last?.text) {
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
                .onChange(of: model.analysis) {
                    if model.chat.isEmpty { return }
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            Button {
                model.onToggle?()
            } label: {
                Image(systemName: model.side == .right ? "chevron.right" : "chevron.left")
                    .font(.system(size: 12, weight: .black))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(HoverButtonStyle())
            .help("Collapse")

            LogoMark(size: 20)
                .padding(4)
                .handCard(fill: Theme.postit, shadow: 3, rotate: -4, radii: .small)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Cognize")
                    .font(Theme.heading(24))
                    .foregroundStyle(Theme.ink)
                    .rotationEffect(.degrees(-2))
                Text(model.isAnalyzing ? "reading your screen…" : "⌥⌘G")
                    .font(Theme.hand(13))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Button {
                model.onCycleSize?()
            } label: {
                Image(systemName: model.sizeMode.icon)
                    .font(.system(size: 12, weight: .black))
                    .foregroundStyle(model.sizeMode == .full ? Theme.accent : Theme.ink)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(HoverButtonStyle())
            .help("Resize (Normal / Large / Full)")
            Button {
                model.showThreads.toggle()
                model.showSettings = false
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 12, weight: .black))
                    .foregroundStyle(model.showThreads ? Theme.accent : Theme.ink)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(HoverButtonStyle())
            .help("Past conversations")
            Button {
                model.showSettings.toggle()
                model.showThreads = false
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12, weight: .black))
                    .foregroundStyle(model.showSettings ? Theme.accent : Theme.ink)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(HoverButtonStyle())
            .help("Settings")
            ResetButton { model.reset() }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            Theme.bg.overlay(Rectangle().fill(Theme.ink).frame(height: 3), alignment: .bottom)
        )
    }
}

struct HoverButtonStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                wobblyShape(.small)
                    .fill(hovering ? Theme.accent.opacity(0.9) : .clear)
                    .overlay(wobblyShape(.small)
                        .strokeBorder(hovering ? Theme.ink : .clear, lineWidth: 2))
                    .animation(.easeOut(duration: 0.1), value: hovering)
            )
            .foregroundStyle(hovering ? Color.white : Theme.ink)
            .rotationEffect(.degrees(hovering ? -3 : 0))
            .animation(.easeOut(duration: 0.1), value: hovering)
            .onHover { hovering = $0 }
    }
}

/// Reset control: spins its icon on click while the conversation clears.
struct ResetButton: View {
    let action: () -> Void
    @State private var spin = 0.0

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.45)) { spin += 360 }
            action()
        } label: {
            Image(systemName: "trash")
                .font(.system(size: 12, weight: .black))
                .foregroundStyle(Theme.ink)
                .rotationEffect(.degrees(-spin))
                .frame(width: 26, height: 26)
        }
        .buttonStyle(HoverButtonStyle())
        .help("Delete this conversation and start a fresh one")
    }
}

// MARK: - Analysis dossier

struct AnalysisView: View {
    let markdown: String
    let isLoading: Bool
    /// The serif "lede" opener is only for the screen briefing, not chat replies.
    var allowLede = true

    var body: some View {
        let blocks = Markdown.parse(markdown)
        VStack(alignment: .leading, spacing: 12) {
            if blocks.isEmpty && isLoading {
                ThinkingCard()
            }
            ForEach(Array(sections(from: blocks).enumerated()), id: \.element.id) { index, section in
                SectionCard(section: section, isLede: allowLede && index == 0 && section.title == nil)
                    .streamIn()
            }
            if !blocks.isEmpty && isLoading {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Still writing…")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }

    struct Section: Identifiable {
        let id: String
        let title: String?
        let blocks: [MDBlock]
    }

    private func sections(from blocks: [MDBlock]) -> [Section] {
        var result: [Section] = []
        var title: String?
        var current: [MDBlock] = []
        func flush() {
            if title != nil || !current.isEmpty {
                result.append(Section(id: (title ?? "intro") + "\(result.count)", title: title, blocks: current))
            }
            current = []
        }
        for block in blocks {
            if case .heading(let text) = block {
                flush()
                title = text
            } else {
                current.append(block)
            }
        }
        flush()
        return result
    }
}

struct SectionCard: View {
    let section: AnalysisView.Section
    var isLede = false

    // Deterministic slight tilt + alternating wobble so cards feel hand-placed.
    private var seed: Int { abs((section.id).hashValue) }
    private var tilt: Double { isLede ? 0 : [-1.5, 1.0, -1.0, 1.5][seed % 4] }
    private var radii: WobbleRadii { seed % 2 == 0 ? .card : .cardAlt }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title = section.title {
                Text(title.uppercased())
                    .font(Theme.heading(12))
                    .tracking(0.5)
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .handCard(fill: Theme.postit, shadow: 2, rotate: -2, radii: .small)
                    .padding(.bottom, 2)
            }
            ForEach(section.blocks) { block in
                if isLede, case .paragraph(let text) = block {
                    LedeText(text: text)
                } else {
                    BlockView(block: block)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(4)
        .handCard(fill: .white, shadow: isLede ? 6 : 4, rotate: tilt, radii: radii)
    }
}

struct BlockView: View {
    let block: MDBlock

    var body: some View {
        switch block {
        case .heading(let text):
            Text(Markdown.inline(text))
                .font(Theme.heading(16))
                .foregroundStyle(Theme.ink)
        case .paragraph(let text):
            Text(Markdown.inline(text))
                .font(Theme.body)
                .lineSpacing(3)
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
        case .bullet(let text):
            HStack(alignment: .top, spacing: 8) {
                Text("✎")
                    .font(Theme.heading(13))
                    .foregroundStyle(Theme.accent)
                Text(Markdown.inline(text))
                    .font(Theme.body)
                    .lineSpacing(3)
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
            }
        case .numbered(let number, let text):
            HStack(alignment: .top, spacing: 9) {
                Text("\(number).")
                    .font(Theme.heading(15))
                    .foregroundStyle(Theme.accent)
                Text(Markdown.inline(text))
                    .font(Theme.body)
                    .lineSpacing(3)
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
            }
        case .flow(let edges):
            FlowDiagram(edges: edges)
        case .math(let latex):
            MathBlock(latex: latex)
        case .actions(let actions):
            HStack(spacing: 8) {
                ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                    NotionButton(title: action.label, primary: action.kind == .open) {
                        switch action.kind {
                        case .open:
                            if let url = URL(string: action.value) { NSWorkspace.shared.open(url) }
                        case .copy:
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(action.value, forType: .string)
                        }
                    }
                }
            }
        case .code(let code):
            Text(code)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.ink)
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .handCard(fill: Theme.muted, shadow: 3, radii: .small)
                .textSelection(.enabled)
        }
    }
}

/// The opening line, set larger in the marker heading font like a note title.
struct LedeText: View {
    let text: String

    var body: some View {
        Text(Markdown.inline(text.trimmingCharacters(in: .whitespaces)))
            .font(Theme.heading(19))
            .lineSpacing(3)
            .foregroundStyle(Theme.ink)
            .textSelection(.enabled)
    }
}

/// A gently hand-drawn divider: a low-amplitude sine wave in hairline gray.
struct WavyDivider: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            let midY = size.height / 2
            let amplitude: CGFloat = 1.6
            let wavelength: CGFloat = 26
            path.move(to: CGPoint(x: 0, y: midY))
            var x: CGFloat = 0
            while x <= size.width {
                let y = midY + sin(x / wavelength * .pi * 2) * amplitude
                path.addLine(to: CGPoint(x: x, y: y))
                x += 2
            }
            context.stroke(path, with: .color(Theme.accent),
                           style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
        }
        .frame(height: 8)
        .padding(.horizontal, 24)
    }
}

// MARK: - Flow diagram

struct FlowDiagram: View {
    let edges: [FlowEdge]

    private var nodes: [String] {
        var seen: [String] = []
        for edge in edges {
            if !seen.contains(edge.from) { seen.append(edge.from) }
            if !seen.contains(edge.to) { seen.append(edge.to) }
        }
        return seen
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(nodes.enumerated()), id: \.offset) { index, node in
                HStack(spacing: 10) {
                    Text(node)
                        .font(Theme.hand(14))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .handCard(fill: index == 0 ? Theme.postit : .white,
                                  shadow: 3,
                                  rotate: [-2.0, 1.5, -1.0][index % 3],
                                  radii: index % 2 == 0 ? .small : WobbleRadii(tl: 5, tr: 13, bl: 12, br: 4))
                    Spacer()
                }
                if index < nodes.count - 1 {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 13, weight: .black))
                        .foregroundStyle(Theme.accent)
                        .rotationEffect(.degrees(index % 2 == 0 ? -6 : 5))
                        .padding(.leading, 22)
                        .padding(.vertical, 4)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - States

/// Skeleton shimmer shown while the screen analysis is in flight — a soft
/// gradient sweep across placeholder content rows.
struct ThinkingCard: View {
    @State private var sweep = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("sketching what's on your screen…")
                .font(Theme.heading(15))
                .foregroundStyle(Theme.ink)
                .rotationEffect(.degrees(-1.5))
            skeletonGroup(titleWidth: 90, lines: [1.0, 0.86, 0.62])
            skeletonGroup(titleWidth: 120, lines: [1.0, 0.74])
            skeletonGroup(titleWidth: 70, lines: [0.92, 0.8, 0.5])
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .onAppear { sweep = true }
    }

    private func skeletonGroup(titleWidth: CGFloat, lines: [CGFloat]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            shimmerBar(height: 10).frame(width: titleWidth)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, fraction in
                GeometryReader { geo in
                    shimmerBar(height: 8).frame(width: geo.size.width * fraction)
                }
                .frame(height: 8)
            }
        }
    }

    private func shimmerBar(height: CGFloat) -> some View {
        Capsule()
            .fill(Theme.muted)
            .overlay(
                LinearGradient(colors: [Theme.muted, Theme.shimmerMid, Theme.muted],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: 120)
                    .offset(x: sweep ? 260 : -260)
                    .animation(.linear(duration: 1.4).repeatForever(autoreverses: false), value: sweep)
            )
            .clipShape(Capsule())
            .frame(height: height)
    }
}

struct ErrorCard: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .black))
                    .foregroundStyle(Theme.accent)
                Text("heads up!")
                    .font(Theme.heading(16))
                    .foregroundStyle(Theme.ink)
            }
            Text(message)
                .font(Theme.body)
                .lineSpacing(3)
                .foregroundStyle(Theme.ink)
            HStack(spacing: 8) {
                NotionButton(title: "Try again", primary: true, action: retry)
                if message.contains("Ollama") {
                    NotionButton(title: "Start Ollama", primary: false) {
                        let task = Process()
                        task.launchPath = "/bin/zsh"
                        task.arguments = ["-lc", "brew services start ollama || (nohup ollama serve >/dev/null 2>&1 &)"]
                        try? task.run()
                    }
                }
                if message.contains("Screen Recording") {
                    NotionButton(title: "Open Settings", primary: false) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// Hand-drawn button: wobbly white pill with a hard offset shadow. Hover
/// fills with accent (or blue for secondary) and text goes white; pressing
/// "presses flat" by translating onto its shadow.
struct NotionButton: View {
    let title: String
    let primary: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title.uppercased())
                .font(Theme.heading(13))
                .tracking(0.5)
                .foregroundStyle(hovering ? Color.white : (primary ? Color.white : Theme.ink))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
        }
        .buttonStyle(HandButtonStyle(
            base: primary ? Theme.accent : .white,
            hover: primary ? Theme.blue : Theme.accent,
            hovering: hovering))
        .onHover { hovering = $0 }
    }
}

/// Shared physics for hand-drawn buttons: hard shadow at rest, translate onto
/// the shadow (flat) when pressed.
struct HandButtonStyle: ButtonStyle {
    var base: Color
    var hover: Color
    var hovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = wobblyShape(.button)
        let pressed = configuration.isPressed
        return configuration.label
            .background(shape.fill(hovering ? hover : base))
            .overlay(shape.strokeBorder(Theme.ink, lineWidth: 2.5))
            .background(shape.fill(Theme.ink).offset(x: pressed ? 0 : 4, y: pressed ? 0 : 4))
            .offset(x: pressed ? 4 : 0, y: pressed ? 4 : 0)
            .animation(.easeOut(duration: 0.1), value: pressed)
            .animation(.easeOut(duration: 0.1), value: hovering)
    }
}

// Kept for compatibility; hand-drawn press-flat feel.
struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .offset(x: configuration.isPressed ? 2 : 0, y: configuration.isPressed ? 2 : 0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
