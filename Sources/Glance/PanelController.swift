import AppKit
import SwiftUI

/// Borderless panels refuse key status by default, which silently kills
/// keyboard input in the chat field — force-allow it.
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Owns the edge-docked NSPanel. Collapsed: a small floating arrow button
/// hugging the right screen edge (vertically centered). Expanded: a
/// full-height 380pt sidebar.
@MainActor
final class PanelController {
    static let buttonWidth: CGFloat = 26
    static let buttonHeight: CGFloat = 60
    static let expandedWidth: CGFloat = 380

    private let panel: NSPanel
    let model = GlanceModel()

    private(set) var isExpanded = false

    init() {
        panel = KeyablePanel(contentRect: Self.collapsedFrame(),
                        styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                        backing: .buffered,
                        defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false

        model.onToggle = { [weak self] in self?.toggle() }

        let host = NSHostingView(rootView: RootView(model: model))
        host.frame = NSRect(origin: .zero, size: panel.frame.size)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
    }

    private static func collapsedFrame() -> NSRect {
        let vis = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        return NSRect(x: vis.maxX - buttonWidth,
                      y: vis.midY - buttonHeight / 2,
                      width: buttonWidth,
                      height: buttonHeight)
    }

    private static func expandedFrame() -> NSRect {
        let vis = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        return NSRect(x: vis.maxX - expandedWidth,
                      y: vis.minY,
                      width: expandedWidth,
                      height: vis.height)
    }

    func show() {
        panel.orderFrontRegardless()
    }

    func toggle() {
        isExpanded ? collapse() : expand()
    }

    /// Voice entry point: open the panel and ask the question.
    func ask(_ question: String) {
        expand()
        model.send(question)
    }

    func expand() {
        guard !isExpanded else { return }
        isExpanded = true
        model.isExpanded = true
        animate(to: Self.expandedFrame())
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.panelOpened()
    }

    func collapse() {
        guard isExpanded else { return }
        isExpanded = false
        model.isExpanded = false
        animate(to: Self.collapsedFrame())
    }

    private func animate(to target: NSRect) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(target, display: true)
        }
    }
}
