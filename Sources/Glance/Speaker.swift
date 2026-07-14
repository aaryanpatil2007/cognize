import AVFoundation

/// Local text-to-speech for spoken replies (no network, no key).
@MainActor
final class Speaker {
    static let shared = Speaker()
    private let synthesizer = AVSpeechSynthesizer()

    /// Speaks the given markdown-ish text, stripped to plain prose.
    func speak(_ text: String) {
        stop()
        let plain = text
            .replacingOccurrences(of: #"```[\s\S]*?```"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[#*_`>\[\]]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !plain.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: String(plain.prefix(1200)))
        utterance.rate = 0.5
        if let premium = AVSpeechSynthesisVoice.speechVoices().first(where: {
            $0.language.hasPrefix("en") && $0.quality == .premium
        }) {
            utterance.voice = premium
        } else {
            utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        }
        synthesizer.speak(utterance)
    }

    func stop() {
        streamBuffer = ""
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    }

    // MARK: Streaming

    private var streamBuffer = ""

    /// Call `beginStream()` once, feed tokens as they arrive; complete
    /// sentences are spoken immediately so the voice starts before the
    /// full reply is generated.
    func beginStream() {
        stop()
    }

    func feed(_ token: String) {
        streamBuffer += token
        // Flush whenever a sentence boundary appears.
        while let range = streamBuffer.rangeOfCharacter(from: CharacterSet(charactersIn: ".!?\n")) {
            let sentence = String(streamBuffer[..<range.upperBound])
            streamBuffer.removeSubrange(..<range.upperBound)
            enqueue(sentence)
        }
    }

    func endStream() {
        if !streamBuffer.isEmpty { enqueue(streamBuffer); streamBuffer = "" }
    }

    private func enqueue(_ text: String) {
        let plain = text
            .replacingOccurrences(of: #"[#*_`>\[\]]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard plain.count > 1 else { return }
        let utterance = AVSpeechUtterance(string: plain)
        utterance.rate = 0.5
        utterance.voice = preferredVoice
        synthesizer.speak(utterance)   // AVSpeechSynthesizer queues utterances
    }

    private var preferredVoice: AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice.speechVoices().first {
            $0.language.hasPrefix("en") && $0.quality == .premium
        } ?? AVSpeechSynthesisVoice(language: "en-US")
    }
}
