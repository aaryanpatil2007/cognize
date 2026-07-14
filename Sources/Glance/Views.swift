import SwiftUI

// MARK: - Root

struct RootView: View {
    @ObservedObject var model: GlanceModel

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
    @ObservedObject var model: GlanceModel
    @State private var hovering = false

    var body: some View {
        Image(systemName: "chevron.left")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(hovering ? Theme.textPrimary : Theme.textSecondary)
            .frame(width: 20, height: 52)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10)
                .fill(hovering ? Theme.hover : Color.white)
                .overlay(
                    UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10)
                        .strokeBorder(Theme.border, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.10), radius: 6, y: 2)
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { model.onToggle?() }
        .help("Open Glance (⌥⌘G)")
    }
}

// MARK: - Expanded sidebar

struct SidebarView: View {
    @ObservedObject var model: GlanceModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.border)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let error = model.errorMessage {
                            ErrorCard(message: error) { model.beginAnalysis() }
                        } else {
                            AnalysisView(markdown: model.analysis, isLoading: model.isAnalyzing)
                        }
                        ForEach(model.chat) { message in
                            ThreadMessageView(message: message)
                        }
                        Color.clear.frame(height: 1).id("thread-bottom")
                    }
                    .padding(16)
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
            Divider().overlay(Theme.border)
            ChatInputBar(model: model)
        }
        .background(Color.white)
        .overlay(
            Rectangle().fill(Theme.border).frame(width: 1),
            alignment: .leading
        )
    }

    private var header: some View {
        HStack(spacing: 9) {
            Button {
                model.onToggle?()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.clear))
            }
            .buttonStyle(HoverButtonStyle())
            .help("Collapse")

            VStack(alignment: .leading, spacing: 0) {
                Text("Glance")
                    .font(.system(size: 14, weight: .semibold))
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
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(HoverButtonStyle())
            .help("Re-analyze the screen")
            Button {
                model.reset()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(HoverButtonStyle())
            .help("Reset conversation and start fresh")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white)
    }
}

struct HoverButtonStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(configuration.isPressed ? Theme.border : (hovering ? Theme.hover : .clear))
            )
            .onHover { hovering = $0 }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let title = section.title {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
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
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
        case .paragraph(let text):
            Text(Markdown.inline(text))
                .font(.system(size: 12.5))
                .lineSpacing(4)
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
        case .bullet(let text):
            HStack(alignment: .top, spacing: 8) {
                Text("•")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                Text(Markdown.inline(text))
                    .font(.system(size: 12.5))
                    .lineSpacing(3.5)
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
            }
        case .numbered(let number, let text):
            HStack(alignment: .top, spacing: 9) {
                Text("\(number).")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Text(Markdown.inline(text))
                    .font(.system(size: 12.5))
                    .lineSpacing(3.5)
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
            }
        case .flow(let edges):
            FlowDiagram(edges: edges)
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

struct ThinkingCard: View {
    @State private var phase = false

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkle")
                .font(.system(size: 20))
                .foregroundStyle(Theme.accent)
                .opacity(phase ? 0.35 : 1)
                .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: phase)
                .onAppear { phase = true }
            Text("Analyzing your screen")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text("Reading content, detecting questions,\nand gathering context…")
                .font(.system(size: 11))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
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
                    .font(.system(size: 12))
                    .foregroundStyle(Color(red: 0xCB/255, green: 0x91/255, blue: 0x2F/255))
                Text("Something needs attention")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
            }
            Text(message)
                .font(.system(size: 12))
                .lineSpacing(3.5)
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
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
