import SwiftUI
import Carbon.HIToolbox

/// A configurable chord hotkey (Carbon virtual key + Carbon modifier mask).
struct KeyChord: Codable, Equatable {
    var keyCode: Int
    var modifiers: Int   // cmdKey | optionKey | controlKey | shiftKey

    var display: String {
        var s = ""
        if modifiers & controlKey != 0 { s += "⌃" }
        if modifiers & optionKey != 0 { s += "⌥" }
        if modifiers & shiftKey != 0 { s += "⇧" }
        if modifiers & cmdKey != 0 { s += "⌘" }
        s += KeyNames.name(for: keyCode)
        return s
    }
}

/// The modifier the user holds for push-to-talk voice.
enum HoldModifier: String, Codable, CaseIterable {
    case option, control, command, function

    var display: String {
        switch self {
        case .option: return "⌥ Option"
        case .control: return "⌃ Control"
        case .command: return "⌘ Command"
        case .function: return "fn Function"
        }
    }
    var flag: NSEvent.ModifierFlags {
        switch self {
        case .option: return .option
        case .control: return .control
        case .command: return .command
        case .function: return .function
        }
    }
}

/// UserDefaults-backed settings, editable from the Dashboard.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @AppStorage("ollamaModel") var ollamaModel = "qwen2.5vl:7b"
    @AppStorage("llmProvider") private var providerRaw = LLMProvider.local.rawValue
    var provider: LLMProvider {
        get { LLMProvider(rawValue: providerRaw) ?? .local }
        set { providerRaw = newValue.rawValue; objectWillChange.send() }
    }
    @AppStorage("anthropicModel") var anthropicModel = "claude-sonnet-5"
    @AppStorage("openaiModel") var openaiModel = "gpt-4o"
    @AppStorage("anthropicKey") var anthropicKey = ""
    @AppStorage("openaiKey") var openaiKey = ""
    @AppStorage("spokenReplies") var spokenReplies = false
    @AppStorage("ttsVoice") var ttsVoice = ""
    @AppStorage("includeClipboard") var includeClipboard = false
    @AppStorage("screenHistoryEnabled") var screenHistoryEnabled = false
    @AppStorage("screenHistoryIntervalMin") var screenHistoryIntervalMin = 10
    @AppStorage("memoryEnabled") var memoryEnabled = true
    @AppStorage("launchAtLogin") var launchAtLogin = false
    @AppStorage("accentHex") var accentHex = "2383E2" { didSet { Theme.refreshAccent() } }

    // Hotkeys — persisted as JSON so the whole chord travels together.
    @Published var togglePanel = KeyChord(keyCode: kVK_ANSI_G, modifiers: optionKey | cmdKey)
    @Published var spotlight = KeyChord(keyCode: kVK_Space, modifiers: optionKey)
    @Published var selectionAsk = KeyChord(keyCode: kVK_ANSI_S, modifiers: optionKey | cmdKey)
    @Published var voiceHold: HoldModifier = .option

    /// Called whenever a hotkey binding changes, so the manager re-registers.
    var onHotkeysChanged: (() -> Void)?

    private init() {
        load()
    }

    func load() {
        let d = UserDefaults.standard
        if let c = decode(d.data(forKey: "hk_toggle"), as: KeyChord.self) { togglePanel = c }
        if let c = decode(d.data(forKey: "hk_spotlight"), as: KeyChord.self) { spotlight = c }
        if let c = decode(d.data(forKey: "hk_selection"), as: KeyChord.self) { selectionAsk = c }
        if let raw = d.string(forKey: "hk_voiceHold"), let h = HoldModifier(rawValue: raw) { voiceHold = h }
    }

    func saveHotkeys() {
        let d = UserDefaults.standard
        d.set(encode(togglePanel), forKey: "hk_toggle")
        d.set(encode(spotlight), forKey: "hk_spotlight")
        d.set(encode(selectionAsk), forKey: "hk_selection")
        d.set(voiceHold.rawValue, forKey: "hk_voiceHold")
        onHotkeysChanged?()
    }

    private func encode<T: Encodable>(_ v: T) -> Data? { try? JSONEncoder().encode(v) }
    private func decode<T: Decodable>(_ d: Data?, as: T.Type) -> T? {
        guard let d else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }
}

/// Minimal virtual-keycode → label map for display and recording.
enum KeyNames {
    static func name(for keyCode: Int) -> String {
        if let n = map[keyCode] { return n }
        return "Key\(keyCode)"
    }
    static let map: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E",
        kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J",
        kVK_ANSI_K: "K", kVK_ANSI_L: "L", kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O",
        kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X", kVK_ANSI_Y: "Y",
        kVK_ANSI_Z: "Z", kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
        kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8",
        kVK_ANSI_9: "9", kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab",
        kVK_ANSI_Slash: "/", kVK_ANSI_Period: ".", kVK_ANSI_Comma: ",", kVK_ANSI_Semicolon: ";",
    ]
}
