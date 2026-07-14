import AppKit
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate {
    var panelController: PanelController!
    private var voiceController: VoiceController?
    private var hotKeyRef: EventHotKeyRef?

    func applicationDidFinishLaunching(_ notification: Notification) {
        panelController = PanelController()
        panelController.show()
        registerHotKey()
        voiceController = VoiceController { [weak self] transcript in
            self?.panelController.ask(transcript)
        }
    }

    // ⌥⌘G toggles the panel
    private func registerHotKey() {
        let hotKeyID = EventHotKeyID(signature: OSType(0x474C4E43), id: 1) // 'GLNC'
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData -> OSStatus in
            let delegate = Unmanaged<AppDelegate>.fromOpaque(userData!).takeUnretainedValue()
            DispatchQueue.main.async { delegate.panelController.toggle() }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), nil)

        RegisterEventHotKey(UInt32(kVK_ANSI_G),
                            UInt32(optionKey | cmdKey),
                            hotKeyID,
                            GetApplicationEventTarget(),
                            0,
                            &hotKeyRef)
    }
}
