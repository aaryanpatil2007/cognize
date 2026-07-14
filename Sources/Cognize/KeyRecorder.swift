import SwiftUI
import Carbon.HIToolbox

/// Records a chord (modifiers + key). Click "Change", press the combo, and it
/// captures it. A live "test" dot lights up green whenever you press the
/// currently-bound chord, so you can confirm it's the right one.
struct KeyChordRecorder: View {
    let title: String
    let subtitle: String
    @Binding var chord: KeyChord
    var onChange: () -> Void

    @State private var recording = false
    @State private var testLit = false
    @State private var monitors: [Any] = []
    @State private var recordMonitor: Any?

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.body).foregroundStyle(Theme.textPrimary)
                Text(subtitle).font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            // Test indicator.
            Circle()
                .fill(testLit ? Theme.success : Theme.border)
                .frame(width: 8, height: 8)
                .help(testLit ? "Detected!" : "Press the shortcut to test")
            Button {
                recording ? stopRecording() : startRecording()
            } label: {
                Text(recording ? "Press keys…" : chord.display)
                    .font(Theme.mono)
                    .foregroundStyle(recording ? Theme.accent : Theme.textPrimary)
                    .frame(minWidth: 92)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7)
                        .fill(recording ? Theme.accent.opacity(0.08) : Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 7)
                            .strokeBorder(recording ? Theme.accent : Theme.border, lineWidth: 1)))
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
        .onAppear(perform: installTestMonitor)
        .onDisappear(perform: teardown)
    }

    private func installTestMonitor() {
        let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if !recording, matches(event) { flashTest() }
            return event
        }
        if let m { monitors.append(m) }
        let g = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
            if !recording, matches(event) { flashTest() }
        }
        if let g { monitors.append(g) }
    }

    private func startRecording() {
        recording = true
        recordMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            capture(event)
            return nil   // swallow keystrokes only while actively recording
        }
    }

    private func stopRecording() {
        recording = false
        if let recordMonitor { NSEvent.removeMonitor(recordMonitor) }
        recordMonitor = nil
    }

    private func capture(_ event: NSEvent) {
        // Escape (53) or a bare key with no modifiers cancels recording.
        let mods = carbonModifiers(from: event.modifierFlags)
        guard mods != 0, event.keyCode != 53 else { stopRecording(); return }
        chord = KeyChord(keyCode: Int(event.keyCode), modifiers: mods)
        stopRecording()
        onChange()
    }

    private func matches(_ event: NSEvent) -> Bool {
        Int(event.keyCode) == chord.keyCode &&
        carbonModifiers(from: event.modifierFlags) == chord.modifiers
    }

    private func flashTest() {
        testLit = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { testLit = false }
    }

    private func carbonModifiers(from flags: NSEvent.ModifierFlags) -> Int {
        var m = 0
        if flags.contains(.command) { m |= cmdKey }
        if flags.contains(.option) { m |= optionKey }
        if flags.contains(.control) { m |= controlKey }
        if flags.contains(.shift) { m |= shiftKey }
        return m
    }

    private func teardown() {
        for m in monitors { NSEvent.removeMonitor(m) }
        monitors = []
        if let recordMonitor { NSEvent.removeMonitor(recordMonitor) }
        recordMonitor = nil
    }
}

/// Records the push-to-talk hold modifier: pick one, then hold it to confirm
/// the green dot lights up.
struct HoldModifierRecorder: View {
    @Binding var hold: HoldModifier
    var onChange: () -> Void

    @State private var testLit = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Voice push-to-talk").font(Theme.body).foregroundStyle(Theme.textPrimary)
                Text("Hold this key alone, speak, release to ask").font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Circle()
                .fill(testLit ? Theme.success : Theme.border)
                .frame(width: 8, height: 8)
                .help("Hold the key to test")
            Picker("", selection: Binding(get: { hold }, set: { hold = $0; onChange() })) {
                ForEach(HoldModifier.allCases, id: \.self) { Text($0.display).tag($0) }
            }
            .labelsHidden()
            .frame(width: 140)
        }
        .padding(.vertical, 4)
        .onAppear {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
                let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                if flags == hold.flag { flashTest() }
                return event
            }
        }
        .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) } }
    }

    private func flashTest() {
        testLit = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { testLit = false }
    }
}
