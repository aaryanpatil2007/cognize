import SwiftUI

// MARK: - Root

struct RootView: View {
    @ObservedObject var model: GlanceModel

    var body: some View {
        HStack(spacing: 0) {
            CollapsedTab(model: model)
            if model.isExpanded {
                SidebarView(model: model)
                    .transition(.move(edge: .trailing))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .background(PanelBackground())
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18))
        .animation(.easeInOut(duration: 0.28), value: model.isExpanded)
    }
}

struct PanelBackground: View {
    var body: some View {
        ZStack {
            VisualEffectView()
            Theme.bg.opacity(0.82)
            LinearGradient(colors: [Theme.accent.opacity(0.16), .clear, Theme.accent2.opacity(0.10)],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }
}

struct VisualEffectView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.state = .active
        view.blendingMode = .behindWindow
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

// MARK: - Collapsed edge tab

struct CollapsedTab: View {
    @ObservedObject var model: GlanceModel
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: model.isExpanded ? "chevron.right" : "chevron.left")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.textSecondary)
            Circle()
                .fill(Theme.accentGradient)
                .frame(width: 8, height: 8)
                .shadow(color: Theme.accent.opacity(0.8), radius: hovering ? 8 : 4)
            Text("GLANCE")
                .font(.system(size: 9, weight: .heavy, design: .rounded))
                .tracking(2.5)
                .foregroundStyle(Theme.textSecondary)
                .rotationEffect(.degrees(90))
                .fixedSize()
                .frame(height: 64)
            Spacer()
        }
        .frame(width: PanelController.collapsedWidth)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .background(hovering ? Color.white.opacity(0.06) : .clear)
        .onHover { hovering = $0 }
        .onTapGesture { model.onToggle?() }
    }
}

// MARK: - Expanded sidebar

struct SidebarView: View {
    @ObservedObject var model: GlanceModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.cardStroke)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let error = model.errorMessage {
                        ErrorCard(message: error) { model.beginAnalysis() }
                    } else {
                        AnalysisView(markdown: model.analysis, isLoading: model.isAnalyzing)
                    }
                }
                .padding(16)
            }
            Divider().overlay(Theme.cardStroke)
            ChatView(model: model)
        }
        .frame(width: PanelController.expandedWidth - PanelController.collapsedWidth)
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.accentGradient)
                    .frame(width: 28, height: 28)
                Image(systemName: "eye.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Glance")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text(model.isAnalyzing ? "Reading your screen…" : "Screen copilot")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Button {
                model.beginAnalysis()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.plain)
            .help("Re-analyze the screen")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// MARK: - Analysis dossier

struct AnalysisView: View {
    let markdown: String
    let isLoading: Bool

    var body: some View {
        let blocks = Markdown.parse(markdown)
        VStack(alignment: .leading, spacing: 12) {
            if blocks.isEmpty && isLoading {
                ThinkingCard()
            }
            ForEach(sections(from: blocks), id: \.id) { section in
                SectionCard(section: section)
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

    private var icon: String {
        switch section.title?.lowercased() ?? "" {
        case let t where t.contains("glance"): return "sparkles"
        case let t where t.contains("question"): return "questionmark.circle.fill"
        case let t where t.contains("context"): return "books.vertical.fill"
        case let t where t.contains("concept"): return "key.fill"
        case let t where t.contains("flow"): return "arrow.triangle.branch"
        case let t where t.contains("suggestion"): return "lightbulb.fill"
        default: return "text.alignleft"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title = section.title {
                HStack(spacing: 7) {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.accentGradient)
                    Text(title.uppercased())
                        .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                        .tracking(1.4)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            ForEach(section.blocks) { block in
                BlockView(block: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct BlockView: View {
    let block: MDBlock

    var body: some View {
        switch block {
        case .heading(let text):
            Text(Markdown.inline(text))
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
        case .paragraph(let text):
            Text(Markdown.inline(text))
                .font(.system(size: 12.5))
                .lineSpacing(3.5)
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
        case .bullet(let text):
            HStack(alignment: .top, spacing: 8) {
                Circle().fill(Theme.accentGradient).frame(width: 5, height: 5).padding(.top, 6)
                Text(Markdown.inline(text))
                    .font(.system(size: 12.5))
                    .lineSpacing(3)
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
            }
        case .numbered(let number, let text):
            HStack(alignment: .top, spacing: 9) {
                Text("\(number)")
                    .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Theme.accentGradient))
                Text(Markdown.inline(text))
                    .font(.system(size: 12.5))
                    .lineSpacing(3)
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
            }
        case .flow(let edges):
            FlowDiagram(edges: edges)
        case .code(let code):
            Text(code)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(Theme.accent2)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.35)))
                .textSelection(.enabled)
        }
    }
}

// MARK: - Flow diagram

struct FlowDiagram: View {
    let edges: [FlowEdge]

    /// Distinct nodes in first-appearance order.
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
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            Capsule()
                                .fill(Theme.card)
                                .overlay(Capsule().strokeBorder(
                                    index == 0 ? AnyShapeStyle(Theme.accentGradient)
                                               : AnyShapeStyle(Theme.cardStroke),
                                    lineWidth: 1.2))
                        )
                    Spacer()
                }
                if index < nodes.count - 1 {
                    Rectangle()
                        .fill(Theme.accentGradient)
                        .frame(width: 2, height: 16)
                        .padding(.leading, 20)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Theme.accent2)
                        .padding(.leading, 15)
                        .padding(.bottom, 4)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - States

struct ThinkingCard: View {
    @State private var phase = false

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(Theme.accentGradient, lineWidth: 2.5)
                    .frame(width: 42, height: 42)
                    .opacity(phase ? 0.25 : 0.9)
                    .scaleEffect(phase ? 1.25 : 0.9)
                Image(systemName: "eye.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.accentGradient)
            }
            .animation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: phase)
            .onAppear { phase = true }
            Text("Analyzing your screen")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
            Text("Reading content, detecting questions,\nand gathering context…")
                .font(.system(size: 11))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .card()
    }
}

struct ErrorCard: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Something needs attention")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
            }
            Text(message)
                .font(.system(size: 12))
                .lineSpacing(3)
                .foregroundStyle(Theme.textSecondary)
            HStack {
                Button("Try again", action: retry)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                if message.contains("Ollama") {
                    Button("Start Ollama") {
                        let task = Process()
                        task.launchPath = "/bin/zsh"
                        task.arguments = ["-lc", "brew services start ollama || (nohup ollama serve >/dev/null 2>&1 &)"]
                        try? task.run()
                    }
                    .buttonStyle(.bordered)
                }
                if message.contains("Screen Recording") {
                    Button("Open Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
