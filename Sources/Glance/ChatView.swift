import SwiftUI

struct ChatView: View {
    @ObservedObject var model: GlanceModel
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if !model.chat.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(model.chat) { message in
                                BubbleView(message: message)
                            }
                        }
                        .padding(14)
                    }
                    .frame(maxHeight: 240)
                    .background(Color.white)
                    .onChange(of: model.chat.last?.text) {
                        if let id = model.chat.last?.id {
                            proxy.scrollTo(id, anchor: .bottom)
                        }
                    }
                }
                Divider().overlay(Theme.border)
            }

            HStack(spacing: 10) {
                TextField("Ask about anything on screen…", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1...4)
                    .focused($focused)
                    .onSubmit(submit)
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
                        .strokeBorder(focused ? Theme.accent.opacity(0.6) : Theme.border, lineWidth: 1))
            )
            .padding(12)
            .background(Color.white)
        }
    }

    private func submit() {
        let text = draft
        draft = ""
        model.send(text)
    }
}

struct BubbleView: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 6) {
                if message.role == .assistant && message.text.isEmpty {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.mini)
                        Text("Thinking…")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                    }
                } else if message.role == .assistant {
                    ForEach(Markdown.parse(message.text)) { block in
                        BlockView(block: block)
                    }
                } else {
                    Text(message.text)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textPrimary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(message.role == .user ? Theme.accent.opacity(0.10) : Theme.bgSecondary)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(message.role == .user ? Theme.accent.opacity(0.35) : Theme.border,
                                          lineWidth: 1))
            )
            if message.role == .assistant { Spacer(minLength: 40) }
        }
        .id(message.id)
    }
}
