import SwiftUI

/// One entry in the unified thread: user questions as right-aligned
/// bubbles, assistant replies rendered with the same rich section cards
/// as the initial screen briefing.
struct ThreadMessageView: View {
    let message: ChatMessage

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 36)
                Text(message.text)
                    .font(Theme.body)
                    .foregroundStyle(Theme.ink)
                    .handCard(fill: Theme.postit, shadow: 3, radii: .card, padding: 12)
            }
        } else if message.text.isEmpty {
            HStack(spacing: 7) {
                ProgressView().controlSize(.small).tint(Theme.accent)
                Text("thinking…")
                    .font(Theme.heading(14))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.leading, 2)
        } else {
            AnalysisView(markdown: message.text, isLoading: false, allowLede: false)
        }
    }
}

/// Pinned input bar at the bottom of the panel.
struct ChatInputBar: View {
    @ObservedObject var model: CognizeModel
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if !model.followUps.isEmpty && !model.isReplying {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.followUps, id: \.self) { chip in
                            FollowUpChip(text: chip) { model.send(chip) }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                }
            }
            inputRow
        }
    }

    private var inputRow: some View {
        let empty = draft.trimmingCharacters(in: .whitespaces).isEmpty
        return HStack(spacing: 10) {
            TextField(model.isReplying ? "queue another question…" : "scribble a question…",
                      text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(Theme.body)
                .foregroundStyle(Theme.ink)
                .lineLimit(1...4)
                .focused($focused)
                .onSubmit(submit)
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { focused = true }
                }
                .onChange(of: model.isExpanded) {
                    if model.isExpanded {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { focused = true }
                    }
                }
            // While replying: a stop button. Otherwise: send (enabled when non-empty).
            if model.isReplying && empty {
                Button { model.stop() } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(wobblyShape(.small).fill(Theme.ink))
                        .overlay(wobblyShape(.small).strokeBorder(Theme.line, lineWidth: 1))
                }
                .buttonStyle(PressScaleStyle())
                .help("Stop")
            } else {
                Button(action: submit) {
                    Image(systemName: model.isReplying ? "arrow.up.circle" : "arrow.up")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(empty ? Theme.ink.opacity(0.4) : .white)
                        .frame(width: 28, height: 28)
                        .background(wobblyShape(.small).fill(empty ? Theme.muted : Theme.accent))
                        .overlay(wobblyShape(.small).strokeBorder(Theme.line, lineWidth: 1))
                }
                .buttonStyle(PressScaleStyle())
                .disabled(empty)
                .help(model.isReplying ? "Queue this question" : "Send")
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            wobblyShape(.button)
                .fill(Color.white)
                .overlay(wobblyShape(.button)
                    .strokeBorder(focused ? Theme.accent.opacity(0.7) : Theme.line, lineWidth: focused ? 1.6 : 1.2))
                .shadow(color: Theme.softShadow, radius: 4, x: 0, y: 2)
                .animation(.easeOut(duration: 0.12), value: focused)
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .background(Theme.bg.overlay(Rectangle().fill(Theme.line).frame(height: 1), alignment: .top))
    }

    private func submit() {
        let text = draft
        draft = ""
        model.send(text)
    }
}

struct FollowUpChip: View {
    let text: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(Theme.hand(13))
                .foregroundStyle(hovering ? .white : Theme.ink)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(wobblyShape(.pill).fill(hovering ? Theme.accent.opacity(0.85) : Theme.muted))
                .overlay(wobblyShape(.pill).strokeBorder(Theme.line, lineWidth: 1))
        }
        .buttonStyle(PressScaleStyle())
        .animation(.easeOut(duration: 0.1), value: hovering)
        .onHover { hovering = $0 }
    }
}
