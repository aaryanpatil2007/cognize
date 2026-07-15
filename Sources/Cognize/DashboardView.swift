import SwiftUI
import AVFoundation

/// The main app window: a dashboard for all configuration, shortcuts (with
/// capture + live test), voice, context, and appearance.
struct DashboardView: View {
    @ObservedObject var model: CognizeModel
    var onTestVoiceHold: () -> Bool = { true }
    var requestScreen: () -> Void = {}

    @ObservedObject private var settings = AppSettings.shared
    @StateObject private var models = OllamaModels()
    @State private var section: Section = .shortcuts
    @State private var memoryCount = 0

    enum Section: String, CaseIterable, Identifiable {
        case shortcuts = "Shortcuts"
        case voice = "Voice"
        case context = "Context & Memory"
        case appearance = "Appearance"
        case general = "General"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .shortcuts: return "command"
            case .voice: return "waveform"
            case .context: return "brain"
            case .appearance: return "paintpalette"
            case .general: return "gearshape"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider().overlay(Theme.border)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    content
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.bgSecondary)
        }
        .frame(minWidth: 640, minHeight: 480)
        .onAppear { memoryCount = model.memory.memories.count }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                LogoMark(size: 26)
                Text("Cognize")
                    .font(Theme.heading(26))
                    .foregroundStyle(Theme.ink)
            }
            .padding(.bottom, 14).padding(.top, 24).padding(.horizontal, 14)

            ForEach(Section.allCases) { s in
                Button { section = s } label: {
                    HStack(spacing: 9) {
                        Image(systemName: s.icon).font(.system(size: 12)).frame(width: 16)
                        Text(s.rawValue).font(Theme.body)
                        Spacer()
                    }
                    .foregroundStyle(section == s ? Theme.accent : Theme.textPrimary)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 7)
                        .fill(section == s ? Theme.accent.opacity(0.10) : .clear))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
            }
            Spacer()
        }
        .frame(width: 190)
        .background(Color.white)
    }

    @ViewBuilder private var content: some View {
        switch section {
        case .shortcuts: shortcutsSection
        case .voice: voiceSection
        case .context: contextSection
        case .appearance: appearanceSection
        case .general: generalSection
        }
    }

    // MARK: Sections

    private var shortcutsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("Shortcuts", "Click a shortcut to change it. The green dot lights up when you press it — a quick way to confirm it works.")
            card {
                KeyChordRecorder(title: "Open / close panel", subtitle: "Toggles the Cognize sidebar",
                                 chord: $settings.togglePanel) { settings.saveHotkeys() }
                Divider().overlay(Theme.border)
                KeyChordRecorder(title: "Quick-ask spotlight", subtitle: "Floating ask box, anywhere",
                                 chord: $settings.spotlight) { settings.saveHotkeys() }
                Divider().overlay(Theme.border)
                KeyChordRecorder(title: "Ask about selection", subtitle: "Explain the highlighted text",
                                 chord: $settings.selectionAsk) { settings.saveHotkeys() }
                Divider().overlay(Theme.border)
                HoldModifierRecorder(hold: $settings.voiceHold) { settings.saveHotkeys() }
            }
        }
    }

    private var voiceSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("Voice", "How Cognize speaks answers back to you.")
            card {
                Toggle("Speak replies aloud", isOn: settings.$spokenReplies).font(Theme.body)
                HStack {
                    Text("Voice").font(Theme.body).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Picker("", selection: settings.$ttsVoice) {
                        Text("Best available").tag("")
                        ForEach(Speaker.availableVoices(), id: \.identifier) { v in
                            Text(voiceName(v)).tag(v.identifier)
                        }
                    }.labelsHidden().frame(width: 200)
                }
                HStack {
                    NotionButton(title: "Test voice", primary: false) {
                        Speaker.shared.speak("Hi, this is how I sound.")
                    }
                    if !Speaker.hasNaturalVoice {
                        NotionButton(title: "Download natural voices", primary: false) {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.universalaccess?SpokenContent")!)
                        }
                    }
                }
                if !Speaker.hasNaturalVoice {
                    Text("Only robotic default voices are installed. Download an English voice marked (Enhanced) or (Premium) — e.g. Ava or Zoe — for natural speech.")
                        .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }

    private var contextSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("Context & Memory", "What Cognize can draw on when answering.")
            card {
                Toggle("Long-term memory", isOn: settings.$memoryEnabled).font(Theme.body)
                Toggle("Include clipboard in questions", isOn: settings.$includeClipboard).font(Theme.body)
                HStack {
                    Text("\(memoryCount) memories stored").font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                    Spacer()
                    NotionButton(title: "Forget all", primary: false) {
                        model.memory.clear(); memoryCount = 0
                    }
                }
            }
            card {
                Toggle("Record a private screen timeline", isOn: settings.$screenHistoryEnabled)
                    .font(Theme.body)
                    .onChange(of: settings.screenHistoryEnabled) { model.screenHistory.applySettings() }
                if settings.screenHistoryEnabled {
                    Stepper("Every \(settings.screenHistoryIntervalMin) min",
                            value: settings.$screenHistoryIntervalMin, in: 2...60, step: 2)
                        .font(Theme.body)
                        .onChange(of: settings.screenHistoryIntervalMin) { model.screenHistory.applySettings() }
                }
                Text("Summaries stay on this Mac. Ask “what was I reading earlier?”")
                    .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("Appearance", "Pick an accent color for Cognize.")
            card {
                HStack(spacing: 10) {
                    ForEach(Theme.accentPresets, id: \.self) { hex in
                        Circle()
                            .fill(Theme.color(hex: hex))
                            .frame(width: 26, height: 26)
                            .overlay(Circle().strokeBorder(Theme.textPrimary.opacity(settings.accentHex == hex ? 0.5 : 0), lineWidth: 2))
                            .onTapGesture { settings.accentHex = hex }
                    }
                    Spacer()
                }
                Text("Applies across the panel, spotlight, and this dashboard.")
                    .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("General", "Choose which AI answers you, and startup.")
            card {
                HStack {
                    Text("Provider").font(Theme.body).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Picker("", selection: Binding(
                        get: { settings.provider },
                        set: { settings.provider = $0 })) {
                        ForEach(LLMProvider.allCases, id: \.self) { Text($0.label).tag($0) }
                    }.labelsHidden().frame(width: 240)
                }
                modelRow
                keyRow
                Text(providerHint)
                    .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
            }
            card {
                Toggle("Launch Cognize at login", isOn: settings.$launchAtLogin)
                    .font(Theme.body)
                    .onChange(of: settings.launchAtLogin) { v in
                        (NSApp.delegate as? AppDelegate)?.applyLaunchAtLogin(v)
                    }
                Text("Keep Cognize running in the background so the side panel is always a click away. Quitting the app removes the panel.")
                    .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    @ViewBuilder private var modelRow: some View {
        if settings.provider == .local {
            localModelPicker
        } else {
            HStack {
                Text("Model").font(Theme.body).foregroundStyle(Theme.textPrimary)
                Spacer()
                let binding = settings.provider == .anthropic ? settings.$anthropicModel : settings.$openaiModel
                Picker("", selection: binding) {
                    ForEach(settings.provider.models, id: \.self) { Text($0).tag($0) }
                    if !settings.provider.models.contains(binding.wrappedValue) {
                        Text(binding.wrappedValue).tag(binding.wrappedValue)
                    }
                }.labelsHidden().frame(width: 240)
            }
        }
    }

    /// Local models as recommendation cards — RAM-aware, with plain-language
    /// guidance and one-tap download.
    private var localModelPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !models.engineReachable {
                engineSetupCard
            }
            Text("Pick a model — we'll download it for you. Your Mac has \(LocalModelInfo.systemRAMGB)GB of memory.")
                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                .opacity(models.engineReachable ? 1 : 0.4)
            ForEach(LocalModelInfo.catalog) { info in
                localCard(info).opacity(models.engineReachable ? 1 : 0.4)
                    .disabled(!models.engineReachable)
            }
        }
        .task { await models.checkEngine(); await models.refresh() }
    }

    private var engineSetupCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Set up local AI").font(Theme.heading(15)).foregroundStyle(Theme.ink)
            Text("Cognize runs models locally through Ollama. It isn't running yet — set it up automatically, no terminal needed.")
                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary).lineSpacing(1.5)
            HStack(spacing: 8) {
                NotionButton(title: models.settingUp ? "Setting up…" : "Set up automatically", primary: true) {
                    Task { await models.setupEngine() }
                }
                if models.settingUp { ProgressView().controlSize(.small).tint(Theme.accent) }
            }
            if !models.setupLog.isEmpty {
                Text(models.setupLog).font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(wobblyShape(.small).fill(Theme.postit.opacity(0.5))
            .overlay(wobblyShape(.small).strokeBorder(Theme.ink, lineWidth: 1.5)))
    }

    private func localCard(_ info: LocalModelInfo) -> some View {
        let selected = settings.ollamaModel == info.id
        let recommended = info.id == LocalModelInfo.recommendedID
        let installed = models.isInstalled(info.id)
        let downloading = models.pulling == info.id
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(info.name).font(Theme.heading(15)).foregroundStyle(Theme.ink)
                if recommended {
                    Text("BEST FOR YOUR MAC").font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Theme.success))
                }
                if !info.fitsThisMac {
                    Text("NEEDS \(info.minRAMGB)GB").font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Theme.textSecondary).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().stroke(Theme.textSecondary.opacity(0.5)))
                }
                Spacer()
                if downloading {
                    Text("\(Int(models.progress * 100))%").font(Theme.mono).foregroundStyle(Theme.accent)
                } else if installed {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(Theme.success)
                } else {
                    Image(systemName: "arrow.down.circle").font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                }
            }
            Text(info.blurb).font(.system(size: 11)).foregroundStyle(Theme.textSecondary).lineSpacing(1.5)
            if downloading {
                ProgressView(value: models.progress).tint(Theme.accent)
                Text(models.statusText).font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(wobblyShape(.small)
            .fill(selected ? Theme.accent.opacity(0.10) : Color.white)
            .overlay(wobblyShape(.small).strokeBorder(selected ? Theme.accent : Theme.border,
                                                      lineWidth: selected ? 2.5 : 1.5)))
        .contentShape(Rectangle())
        .onTapGesture {
            settings.ollamaModel = info.id
            if !installed && models.pulling == nil {
                Task { await models.pull(info.id) }
            }
        }
    }

    @ViewBuilder private var keyRow: some View {
        if settings.provider == .anthropic || settings.provider == .openai {
            HStack {
                Text("API key").font(Theme.body).foregroundStyle(Theme.textPrimary)
                Spacer()
                SecureField("paste key",
                            text: settings.provider == .anthropic ? settings.$anthropicKey : settings.$openaiKey)
                    .textFieldStyle(.plain).font(Theme.mono)
                    .multilineTextAlignment(.trailing).frame(width: 240)
            }
        }
    }

    private var providerHint: String {
        switch settings.provider {
        case .local:
            return "Runs 100% on your Mac — private and free. Cognize downloads the model you pick automatically."
        case .anthropic:
            return "Frontier accuracy and fast streaming. Sonnet 5 is the best speed/quality balance; Haiku is fastest; Opus/Fable are most capable. Your key and screen are sent to Anthropic. Get a key at console.anthropic.com."
        case .openai:
            return "GPT-4o and 4.1 are strong at screen reading. Your key and screen are sent to OpenAI. Get a key at platform.openai.com."
        }
    }

    // MARK: Helpers

    private func sectionTitle(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.heading(24)).foregroundStyle(Theme.ink)
            Text(subtitle).font(Theme.body).foregroundStyle(Theme.textSecondary)
        }
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.border, lineWidth: Theme.hairline)))
            .toggleStyle(.switch)
            .tint(Theme.accent)
            .controlSize(.small)
    }

    private func voiceName(_ v: AVSpeechSynthesisVoice) -> String {
        let q = ["", " (Default)", " (Enhanced)", " (Premium)"][min(3, v.quality.rawValue)]
        return v.name + q
    }
}
