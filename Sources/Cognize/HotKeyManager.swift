import AppKit
import Carbon.HIToolbox

/// Registers the global chord hotkeys from AppSettings and re-registers them
/// whenever the user changes a binding. IDs: 1 = toggle panel, 2 = selection
/// ask, 3 = spotlight.
@MainActor
final class HotKeyManager {
    private var refs: [EventHotKeyRef?] = []
    private var handlerInstalled = false
    private let onFire: (UInt32) -> Void

    init(onFire: @escaping (UInt32) -> Void) {
        self.onFire = onFire
        installHandler()
        reregister()
    }

    private func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData -> OSStatus in
            var hkID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject),
                              EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hkID)
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData!).takeUnretainedValue()
            let id = hkID.id
            DispatchQueue.main.async { manager.onFire(id) }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    func reregister() {
        for ref in refs where ref != nil { UnregisterEventHotKey(ref) }
        refs = []
        let s = AppSettings.shared
        register(s.togglePanel, id: 1)
        register(s.selectionAsk, id: 2)
        register(s.spotlight, id: 3)
    }

    private func register(_ chord: KeyChord, id: UInt32) {
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x434F474E), id: id) // 'COGN'
        RegisterEventHotKey(UInt32(chord.keyCode), UInt32(chord.modifiers),
                            hkID, GetApplicationEventTarget(), 0, &ref)
        refs.append(ref)
    }
}
