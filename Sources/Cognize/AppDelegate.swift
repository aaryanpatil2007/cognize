import AppKit
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate {
    var panelController: PanelController!
    private var voiceController: VoiceController?
    private var spotlight: SpotlightController!
    private var hotKeyRef: EventHotKeyRef?
    private var selectionHotKeyRef: EventHotKeyRef?
    private var spotlightHotKeyRef: EventHotKeyRef?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Request Screen Recording cleanly at launch so the grant binds to
        // this signed binary (avoids the per-capture failure/re-prompt loop).
        ScreenCapture.requestAccess()

        panelController = PanelController()
        panelController.show()
        spotlight = SpotlightController(
            model: panelController.model,
            openPanel: { [weak self] in self?.panelController.expand() })
        // Opening the full panel dismisses the spotlight (content already lives
        // in the shared thread, so it just carries over).
        panelController.onExpand = { [weak self] in self?.spotlight.close() }
        registerHotKey()
        voiceController = VoiceController { [weak self] transcript in
            self?.panelController.ask(transcript, spoken: true)
        }
    }

    /// ⌥⌘S: grab the current selection (via a synthesized ⌘C) and ask
    /// Cognize about just that text.
    private func askAboutSelection() {
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.string(forType: .string)

        let source = CGEventSource(stateID: .combinedSessionState)
        let cDown = CGEvent(keyboardEventSource: source, virtualKey: 8, keyDown: true) // 'c'
        cDown?.flags = .maskCommand
        let cUp = CGEvent(keyboardEventSource: source, virtualKey: 8, keyDown: false)
        cUp?.flags = .maskCommand
        cDown?.post(tap: .cghidEventTap)
        cUp?.post(tap: .cghidEventTap)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            let selection = pasteboard.string(forType: .string)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // Restore what the user had on their clipboard.
            if let saved {
                pasteboard.clearContents()
                pasteboard.setString(saved, forType: .string)
            }
            guard let selection, !selection.isEmpty, selection != saved else { return }
            self?.panelController.ask("Explain this selected text:\n\n\(selection.prefix(1500))")
        }
    }

    // ⌥⌘G toggles the panel; ⌥⌘S asks about the selected text.
    private func registerHotKey() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData -> OSStatus in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject),
                              EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let delegate = Unmanaged<AppDelegate>.fromOpaque(userData!).takeUnretainedValue()
            let id = hotKeyID.id
            DispatchQueue.main.async {
                if id == 1 { delegate.panelController.toggle() }
                if id == 2 { delegate.askAboutSelection() }
                if id == 3 { delegate.spotlight.toggle() }
            }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), nil)

        let toggleID = EventHotKeyID(signature: OSType(0x474C4E43), id: 1) // 'GLNC'
        RegisterEventHotKey(UInt32(kVK_ANSI_G), UInt32(optionKey | cmdKey),
                            toggleID, GetApplicationEventTarget(), 0, &hotKeyRef)

        let selectionID = EventHotKeyID(signature: OSType(0x474C4E43), id: 2)
        RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(optionKey | cmdKey),
                            selectionID, GetApplicationEventTarget(), 0, &selectionHotKeyRef)

        // ⌥Space: quick-ask spotlight.
        let spotlightID = EventHotKeyID(signature: OSType(0x474C4E43), id: 3)
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey),
                            spotlightID, GetApplicationEventTarget(), 0, &spotlightHotKeyRef)
    }
}
