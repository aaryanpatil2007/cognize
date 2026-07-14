import SwiftUI

/// One entry in the unified thread: user questions as right-aligned
/// bubbles, assistant replies rendered with the same rich section cards
/// as the initial screen briefing.
struct ThreadMessageView: View {
    let message: ChatMessage

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 40)
                Text(message.text)
                    .font(Theme.body)
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Theme.accent.opacity(0.10))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1))
                    )
            }
        } else if message.text.isEmpty {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Thinking…")
                    .font(.system(size: 11))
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
        HStack(spacing: 10) {
            TextField("Ask about anything on screen…", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(Theme.body)
                .foregroundStyle(Theme.textPrimary)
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
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(
                        draft.trimmingCharacters(in: .whitespaces).isEmpty || model.isReplying
                            ? Theme.border
                            : Theme.accent))
            }
            .buttonStyle(.plain)
            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || model.isReplying)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(focused ? Theme.accent : Theme.border,
                                  lineWidth: focused ? 1 : Theme.hairline))
                .shadow(color: focused ? Theme.accent.opacity(0.15) : .clear, radius: 3)
                .animation(.easeInOut(duration: 0.15), value: focused)
        )
        .padding(12)
        .background(Color.white)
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
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.accent)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(hovering ? Theme.accent.opacity(0.12) : Theme.accent.opacity(0.06))
                        .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.3), lineWidth: Theme.hairline))
                )
        }
        .buttonStyle(PressScaleStyle())
        .onHover { hovering = $0 }
    }
}
