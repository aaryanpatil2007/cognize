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
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu-bar background utility (like Wispr Flow): no Dock icon, the
        // panel + spotlight are the app; settings open on demand.
        NSApp.setActivationPolicy(.accessory)
        ScreenCapture.requestAccess()

        panelController = PanelController()
        panelController.show()
        spotlight = SpotlightController(
            model: panelController.model,
            openPanel: { [weak self] in self?.panelController.expand() })
        panelController.onExpand = { [weak self] in self?.spotlight.close() }

        hotKeys = HotKeyManager { [weak self] id in self?.fire(id) }
        AppSettings.shared.onHotkeysChanged = { [weak self] in self?.hotKeys?.reregister() }

        voiceController = VoiceController { [weak self] transcript in
            self?.panelController.ask(transcript, spoken: true)
        }

        applyLaunchAtLogin(AppSettings.shared.launchAtLogin)
        setupStatusItem()
    }

    // MARK: Menu bar

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button, let logo = LogoMark.image {
            let icon = NSImage(size: NSSize(width: 18, height: 18))
            icon.lockFocus()
            logo.draw(in: NSRect(x: 0, y: 0, width: 18, height: 18))
            icon.unlockFocus()
            icon.isTemplate = true   // adapts to menu-bar light/dark
            button.image = icon
        } else {
            item.button?.title = "Cognize"
        }

        let menu = NSMenu()
        menu.addItem(withTitle: "Open Cognize (\(AppSettings.shared.togglePanel.display))",
                     action: #selector(togglePanelAction), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(openDashboard), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Cognize", action: #selector(quitApp), keyEquivalent: "q").target = self
        item.menu = menu
        statusItem = item
    }

    @objc private func togglePanelAction() { panelController.toggle() }
    @objc private func openDashboard() { showDashboard() }
    @objc private func quitApp() { NSApp.terminate(nil) }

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
