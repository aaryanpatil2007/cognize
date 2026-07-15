import AppKit
import Carbon.HIToolbox
import SwiftUI
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var panelController: PanelController!
    private var voiceController: VoiceController?
    private var spotlight: SpotlightController!
    private var hotKeys: HotKeyManager?
    private var dashboard: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A real Dock app you can quit normally (⌘Q / app menu / Dock), while
        // the panel + spotlight remain the primary UI. The dashboard opens on
        // demand (Dock click or app menu) — never on spotlight/panel use.
        FontLoader.register()
        // The whole design is a light paper theme — force light appearance so
        // system controls (toggles, steppers, pickers) don't render white text
        // in Dark Mode and vanish against our light backgrounds.
        NSApp.appearance = NSAppearance(named: .aqua)
        NSApp.setActivationPolicy(.regular)
        setupMainMenu()
        ScreenCapture.requestAccess()

        panelController = PanelController()
        panelController.show()
        spotlight = SpotlightController(
            model: panelController.model,
            openPanel: { [weak self] in self?.panelController.expand() })
        panelController.onExpand = { [weak self] in self?.spotlight.close() }
        // Detach: pop the current thread out of the panel into the floating canvas.
        panelController.model.onDetach = { [weak self] in
            self?.panelController.collapse()
            self?.spotlight.open(detached: true)
        }

        hotKeys = HotKeyManager { [weak self] id in self?.fire(id) }
        AppSettings.shared.onHotkeysChanged = { [weak self] in self?.hotKeys?.reregister() }

        voiceController = VoiceController { [weak self] transcript in
            self?.panelController.ask(transcript, spoken: true)
        }

        applyLaunchAtLogin(AppSettings.shared.launchAtLogin)
    }

    @objc private func openDashboard() { showDashboard() }

    // MARK: Main menu (app menu + edit menu)

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App menu — its title becomes the app name automatically.
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Settings…", action: #selector(openDashboard), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Cognize", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Cognize", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        // Edit menu — enables Cut/Copy/Paste/Select-All in text fields.
        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }

    private func fire(_ id: UInt32) {
        switch id {
        case 1: panelController.toggle()
        case 2: askAboutSelection()
        case 3: spotlight.toggle()
        default: break
        }
    }

    // Reopen the dashboard when the Dock icon is clicked with no windows.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { showDashboard() }
        return true
    }

    // MARK: Dashboard window

    func showDashboard() {
        if let dashboard {
            dashboard.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "Cognize"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: DashboardView(
            model: panelController.model,
            onTestVoiceHold: { [weak self] in self?.voiceController != nil },
            requestScreen: { ScreenCapture.requestAccess() }))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        dashboard = window
    }

    // MARK: Launch at login

    func applyLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            // Non-fatal: unsigned/dev builds may not support this.
        }
    }

    /// Grab the current selection (synthesized ⌘C) and ask Cognize about it.
    private func askAboutSelection() {
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.string(forType: .string)

        let source = CGEventSource(stateID: .combinedSessionState)
        let cDown = CGEvent(keyboardEventSource: source, virtualKey: 8, keyDown: true)
        cDown?.flags = .maskCommand
        let cUp = CGEvent(keyboardEventSource: source, virtualKey: 8, keyDown: false)
        cUp?.flags = .maskCommand
        cDown?.post(tap: .cghidEventTap)
        cUp?.post(tap: .cghidEventTap)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            let selection = pasteboard.string(forType: .string)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let saved {
                pasteboard.clearContents()
                pasteboard.setString(saved, forType: .string)
            }
            guard let selection, !selection.isEmpty, selection != saved else { return }
            self?.panelController.ask("Explain this selected text:\n\n\(selection.prefix(1500))")
        }
    }
}
