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
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: onRight ? 10 : 0,
            bottomLeadingRadius: onRight ? 10 : 0,
            bottomTrailingRadius: onRight ? 0 : 10,
            topTrailingRadius: onRight ? 0 : 10)
        Image(systemName: onRight ? "chevron.left" : "chevron.right")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(hovering ? Theme.textPrimary : Theme.textSecondary)
            .offset(x: hovering ? (onRight ? -2 : 2) : 0)
            .animation(.easeInOut(duration: 0.15), value: hovering)
            .frame(width: 20, height: 52)
        .background(
            shape
                .fill(hovering ? Theme.hover : Color.white)
                .overlay(shape.strokeBorder(Theme.border, lineWidth: Theme.hairline))
                .shadow(color: .black.opacity(0.10), radius: 6, y: 2)
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: onRight ? .trailing : .leading)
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
        .background(Color.white)
        .overlay(
            Rectangle().fill(Theme.border).frame(width: 1),
            alignment: model.side == .right ? .leading : .trailing
        )
        .overlay(alignment: model.side == .right ? .leading : .trailing) {
            ResizeHandle(model: model)
        }
    }

    private var threadScroll: some View {
        Group {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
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
                .background(Theme.bgSecondary)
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
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.clear))
            }
            .buttonStyle(HoverButtonStyle())
            .help("Collapse")

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Cognize")
                    .font(.custom("Snell Roundhand", size: 21).weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                Text(model.isAnalyzing ? "reading your screen…" : "⌥⌘G")
                    .font(Theme.mono)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Button {
                model.onCycleSize?()
            } label: {
                Image(systemName: model.isFullWidth ? "arrow.down.right.and.arrow.up.left"
                                                    : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(model.isFullWidth ? Theme.accent : Theme.textSecondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(HoverButtonStyle())
            .help("Resize (or drag the inner edge)")
            Button {
                model.showThreads.toggle()
                model.showSettings = false
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(model.showThreads ? Theme.accent : Theme.textSecondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(HoverButtonStyle())
            .help("Past conversations")
            Button {
                model.showSettings.toggle()
                model.showThreads = false
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(model.showSettings ? Theme.accent : Theme.textSecondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(HoverButtonStyle())
            .help("Settings")
            ResetButton { model.reset() }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white)
    }
}

/// A thin draggable strip on the panel's inner edge for free resizing.
struct ResizeHandle: View {
    @ObservedObject var model: CognizeModel
    @State private var hovering = false
    @State private var dragging = false

    var body: some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: 9)
            .contentShape(Rectangle())
            .overlay(alignment: .center) {
                // Subtle grip that appears on hover/drag.
                RoundedRectangle(cornerRadius: 1)
                    .fill(Theme.textSecondary.opacity(hovering || dragging ? 0.35 : 0))
                    .frame(width: 3, height: 34)
            }
            .onHover { inside in
                hovering = inside
                if inside { NSCursor.resizeLeftRight.set() }
                else if !dragging { NSCursor.arrow.set() }
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        if !dragging { dragging = true; model.onResizeBegin?() }
                        NSCursor.resizeLeftRight.set()
                        model.onResize?(value.translation.width)
                    }
                    .onEnded { _ in
                        dragging = false
                        if !hovering { NSCursor.arrow.set() }
                    }
            )
    }
}

struct HoverButtonStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(configuration.isPressed ? Theme.border : (hovering ? Theme.hover : .clear))
                    .animation(.easeInOut(duration: 0.15), value: hovering)
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(Theme.spring, value: configuration.isPressed)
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
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let title = section.title {
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.3)
                    .foregroundStyle(Theme.textSecondary)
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
        .card()
        .overlay(alignment: .leading) {
            if !isLede {
                Capsule()
                    .fill(Theme.accent.opacity(0.45))
                    .frame(width: 2.5)
                    .padding(.vertical, 12)
                    .offset(x: 0.5)
            }
        }
    }
}

struct BlockView: View {
    let block: MDBlock

    var body: some View {
        switch block {
        case .heading(let text):
            Text(Markdown.inline(text))
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
        case .paragraph(let text):
            Text(Markdown.inline(text))
                .font(Theme.body)
                .lineSpacing(4)
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
        case .bullet(let text):
            HStack(alignment: .top, spacing: 8) {
                Text("•")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                Text(Markdown.inline(text))
                    .font(Theme.body)
                    .lineSpacing(4)
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
            }
        case .numbered(let number, let text):
            HStack(alignment: .top, spacing: 9) {
                Text("\(number).")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Text(Markdown.inline(text))
                    .font(Theme.body)
                    .lineSpacing(4)
                    .foregroundStyle(Theme.textPrimary)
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
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(Color(red: 0xEB/255, green: 0x57/255, blue: 0x57/255))
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.bgSecondary)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.border, lineWidth: 1)))
                .textSelection(.enabled)
        }
    }
}

/// Editorial lede: a large serif drop cap followed by the serif opening line.
struct LedeText: View {
    let text: String

    var body: some View {
        Text(Markdown.inline(text.trimmingCharacters(in: .whitespaces)))
            .font(.system(size: 15, weight: .medium, design: .serif))
            .lineSpacing(5)
            .foregroundStyle(Theme.textPrimary)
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
            context.stroke(path, with: .color(Theme.border), lineWidth: 1)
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
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(index == 0 ? Theme.accent.opacity(0.08) : Theme.bgSecondary)
                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(index == 0 ? Theme.accent.opacity(0.5) : Theme.border,
                                                  lineWidth: 1))
                        )
                    Spacer()
                }
                if index < nodes.count - 1 {
                    VStack(spacing: 1) {
                        Rectangle().fill(Theme.border).frame(width: 1.5, height: 12)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.leading, 18)
                    .padding(.vertical, 2)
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
            Text("Reading your screen…")
                .font(.system(size: 11, weight: .medium))
                .italic()
                .foregroundStyle(Theme.textSecondary)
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
        RoundedRectangle(cornerRadius: height / 2, style: .continuous)
            .fill(Theme.bgSecondary)
            .overlay(
                LinearGradient(colors: [Theme.bgSecondary, Theme.shimmerMid, Theme.bgSecondary],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: 120)
                    .offset(x: sweep ? 260 : -260)
                    .animation(.linear(duration: 1.4).repeatForever(autoreverses: false), value: sweep)
            )
            .clipShape(RoundedRectangle(cornerRadius: height / 2, style: .continuous))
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
                    .font(.system(size: 12))
                    .foregroundStyle(Color(red: 0xCB/255, green: 0x91/255, blue: 0x2F/255))
                Text("Something needs attention")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
            }
            Text(message)
                .font(.system(size: 12))
                .lineSpacing(4)
                .foregroundStyle(Theme.textSecondary)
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

struct NotionButton: View {
    let title: String
    let primary: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(primary ? .white : Theme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(primary ? (hovering ? Theme.accentDeep : Theme.accent)
                                      : (hovering ? Theme.hover : Color.white))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(primary ? .clear : Theme.border, lineWidth: 1))
                )
        }
        .buttonStyle(PressScaleStyle())
        .onHover { hovering = $0 }
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(Theme.spring, value: configuration.isPressed)
    }
}
