import SwiftUI
import AVFoundation

private func voiceLabel(_ voice: AVSpeechSynthesisVoice) -> String {
    let quality = ["", " (Default)", " (Enhanced)", " (Premium)"][min(3, voice.quality.rawValue)]
    return voice.name + quality
}

// MARK: - Past conversations

struct ThreadListView: View {
    @ObservedObject var model: CognizeModel
    @State private var query = ""

    private var results: [ThreadMeta] { model.searchThreads(query) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                TextField("Search conversations…", text: $query)
                    .textFieldStyle(.plain)
                    .font(Theme.body)
                    .foregroundStyle(Theme.textPrimary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.bgSecondary)
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.border, lineWidth: Theme.hairline)))
            .padding(12)

            ScrollView {
                VStack(spacing: 6) {
                    if results.isEmpty {
                        Text(model.threadMetas.isEmpty ? "No conversations yet" : "No matches")
                            .font(Theme.body)
                            .italic()
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.top, 30)
                    }
                    ForEach(results) { thread in
                        ThreadRow(thread: thread,
                                  isCurrent: thread.id == model.currentThreadID,
                                  select: { model.switchTo(threadID: thread.id) },
                                  delete: { model.deleteThread(threadID: thread.id) })
                    }
                }
                .padding(12)
            }
            .background(Theme.bgSecondary)
            Divider().overlay(Theme.border)
            NotionButton(title: "New conversation", primary: true) {
                model.newThread()
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(Color.white)
        }
    }
}

struct ThreadRow: View {
    let thread: ThreadMeta
    let isCurrent: Bool
    let select: () -> Void
    let delete: () -> Void
    @State private var hovering = false

    private var dateText: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: thread.created)
    }

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(thread.title)
                    .font(.system(size: 12.5, weight: isCurrent ? .semibold : .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(dateText)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Button(action: delete) {
                Image(systemName: "trash")
                    .font(.system(size: 11))
                    .foregroundStyle(hovering ? Theme.accent : Theme.textSecondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(HoverButtonStyle())
            .help("Delete this conversation")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isCurrent ? Theme.accent.opacity(0.08) : (hovering ? Theme.hover : Color.white))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(isCurrent ? Theme.accent.opacity(0.4) : Theme.border,
                                  lineWidth: Theme.hairline))
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .onHover { hovering = $0 }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @ObservedObject var model: CognizeModel
    @ObservedObject private var settings = AppSettings.shared
    @State private var memoryCount = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                settingsSection("Model") {
                    HStack {
                        Text("Ollama model")
                            .font(Theme.body)
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        TextField("qwen2.5vl:7b", text: settings.$ollamaModel)
                            .textFieldStyle(.plain)
                            .font(Theme.mono)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 140)
                    }
                    Text("Any vision-capable Ollama model works. Change requires no restart.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textSecondary)
                }

                settingsSection("Voice") {
                    Toggle("Speak replies aloud", isOn: settings.$spokenReplies)
                        .font(Theme.body)
                    HStack {
                        Text("Voice")
                            .font(Theme.body)
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Picker("", selection: settings.$ttsVoice) {
                            Text("Best available").tag("")
                            ForEach(Speaker.availableVoices(), id: \.identifier) { voice in
                                Text(voiceLabel(voice)).tag(voice.identifier)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 170)
                    }
                    if !Speaker.hasNaturalVoice {
                        Text("Your Mac only has robotic default voices. For natural speech, open System Settings → Accessibility → Spoken Content → System Voice → Manage Voices, and download an English voice marked (Enhanced) or (Premium) — e.g. Ava, Zoe, or Evan.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textSecondary)
                        NotionButton(title: "Open Voice Settings", primary: false) {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.universalaccess?SpokenContent")!)
                        }
                    }
                }

                settingsSection("Context") {
                    Toggle("Include clipboard in questions", isOn: settings.$includeClipboard)
                        .font(Theme.body)
                    Toggle("Long-term memory", isOn: settings.$memoryEnabled)
                        .font(Theme.body)
                    HStack {
                        Text("\(memoryCount) memories stored")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        NotionButton(title: "Forget all", primary: false) {
                            model.memory.clear()
                            memoryCount = 0
                        }
                    }
                }

                settingsSection("Screen history") {
                    Toggle("Record a private screen timeline", isOn: settings.$screenHistoryEnabled)
                        .font(Theme.body)
                        .onChange(of: settings.screenHistoryEnabled) {
                            model.screenHistory.applySettings()
                        }
                    if settings.screenHistoryEnabled {
                        Stepper("Every \(settings.screenHistoryIntervalMin) min",
                                value: settings.$screenHistoryIntervalMin, in: 2...60, step: 2)
                            .font(Theme.body)
                            .onChange(of: settings.screenHistoryIntervalMin) {
                                model.screenHistory.applySettings()
                            }
                    }
                    Text("Summaries stay on this Mac. Ask \"what was I reading earlier?\"")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textSecondary)
                    NotionButton(title: "Clear timeline", primary: false) {
                        model.screenHistory.clear()
                    }
                }
            }
            .padding(16)
            .toggleStyle(.switch)
            .controlSize(.mini)
            .tint(Theme.accent)
        }
        .background(Theme.bgSecondary)
        .onAppear { memoryCount = model.memory.memories.count }
    }

    @ViewBuilder
    private func settingsSection(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.3)
                .foregroundStyle(Theme.textSecondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
