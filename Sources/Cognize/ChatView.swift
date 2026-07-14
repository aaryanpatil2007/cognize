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
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .handCard(fill: Theme.postit, shadow: 3, rotate: 1.5, radii: .card)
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
        let empty = draft.trimmingCharacters(in: .whitespaces).isEmpty || model.isReplying
        return HStack(spacing: 10) {
            TextField("scribble a question…", text: $draft, axis: .vertical)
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
            Button(action: submit) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 13, weight: .black))
                    .foregroundStyle(empty ? Theme.ink.opacity(0.4) : .white)
                    .frame(width: 28, height: 28)
                    .background(wobblyShape(.small).fill(empty ? Theme.muted : Theme.accent))
                    .overlay(wobblyShape(.small).strokeBorder(Theme.ink, lineWidth: 2))
            }
            .buttonStyle(PressScaleStyle())
            .disabled(empty)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            wobblyShape(.button)
                .fill(focused ? Color.white : Color.white)
                .overlay(wobblyShape(.button)
                    .strokeBorder(focused ? Theme.blue : Theme.ink, lineWidth: focused ? 3 : 2.5))
                .background(wobblyShape(.button).fill(Theme.ink).offset(x: 3, y: 3))
                .animation(.easeOut(duration: 0.12), value: focused)
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .background(Theme.bg.overlay(Rectangle().fill(Theme.ink).frame(height: 3), alignment: .top))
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
                .background(wobblyShape(.pill).fill(hovering ? Theme.blue : Theme.muted))
                .overlay(wobblyShape(.pill).strokeBorder(Theme.ink, lineWidth: 2))
        }
        .buttonStyle(PressScaleStyle())
        .rotationEffect(.degrees(hovering ? -2 : 0))
        .animation(.easeOut(duration: 0.1), value: hovering)
        .onHover { hovering = $0 }
    }
}
