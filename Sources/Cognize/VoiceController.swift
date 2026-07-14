import AppKit
import SwiftUI

/// Hold-Option push-to-talk. Holding the Option key alone (≥0.35s) opens a
/// small listening overlay at the bottom of the screen; releasing Option
/// sends the transcript to Cognize and expands the panel with the answer.
@MainActor
final class VoiceController {
    private let speech = SpeechRecognizer()
    private var overlay: NSPanel?
    private var holdTimer: Timer?
    private var listening = false
    private var monitors: [Any] = []

    private let onTranscript: (String) -> Void

    init(onTranscript: @escaping (String) -> Void) {
        self.onTranscript = onTranscript

        SpeechRecognizer.requestPermissions()
        // Global key monitoring needs Accessibility trust; this prompts once.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)

        let handler: (NSEvent) -> Void = { [weak self] event in
            Task { @MainActor in self?.flagsChanged(event) }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: handler) {
            monitors.append(global)
        }
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            handler(event)
            return event
        } as Any)
    }

    private func flagsChanged(_ event: NSEvent) {
        let hold = AppSettings.shared.voiceHold.flag
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // The push-to-talk modifier is held alone (no other modifiers).
        if flags == hold {
            guard !listening, holdTimer == nil else { return }
            holdTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.beginListening() }
            }
        } else {
            holdTimer?.invalidate()
            holdTimer = nil
            if listening { endListening(cancelled: flags.contains(hold)) }
        }
    }

    private func beginListening() {
        holdTimer = nil
        guard !listening else { return }
        do {
            try speech.start()
        } catch {
            return
        }
        listening = true
        showOverlay()
    }

    private func endListening(cancelled: Bool) {
        listening = false
        let transcript = speech.stop().trimmingCharacters(in: .whitespacesAndNewlines)
        hideOverlay()
        guard !cancelled, transcript.count > 1 else { return }
        onTranscript(transcript)
    }

    // MARK: Overlay

    private func showOverlay() {
        let vis = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let size = NSSize(width: 380, height: 76)
        let frame = NSRect(x: vis.midX - size.width / 2, y: vis.minY + 28,
                           width: size.width, height: size.height)
        let panel = NSPanel(contentRect: frame,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: VoiceOverlayView(speech: speech))
        panel.orderFrontRegardless()
        overlay = panel
    }

    private func hideOverlay() {
        overlay?.orderOut(nil)
        overlay = nil
    }
}

/// Bottom-of-screen listening pill: live voice bars plus the streaming transcript.
struct VoiceOverlayView: View {
    @ObservedObject var speech: SpeechRecognizer

    var body: some View {
        HStack(spacing: 12) {
            VoiceBars(level: speech.level)
            Text(speech.transcript.isEmpty ? "Listening…" : speech.transcript)
                .font(Theme.body)
                .italic(speech.transcript.isEmpty)
                .foregroundStyle(speech.transcript.isEmpty ? Theme.textSecondary : Theme.textPrimary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("release ⌥ to ask")
                .font(Theme.mono)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: Theme.hairline))
                .shadow(color: .black.opacity(0.14), radius: 14, y: 4)
        )
        .padding(8)
    }
}

struct VoiceBars: View {
    let level: CGFloat
    private let weights: [CGFloat] = [0.5, 0.85, 1.0, 0.7, 0.45]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(weights.enumerated()), id: \.offset) { _, weight in
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: 3, height: 6 + 22 * min(1, level * weight * 1.6))
                    .animation(.easeOut(duration: 0.12), value: level)
            }
        }
        .frame(width: 28, height: 30)
    }
}
