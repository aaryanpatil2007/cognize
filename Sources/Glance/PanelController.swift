import AppKit
import SwiftUI

/// Owns the edge-docked NSPanel: a slim collapsed tab on the right screen
/// edge that expands into the full sidebar.
@MainActor
final class PanelController {
    static let collapsedWidth: CGFloat = 26
    static let expandedWidth: CGFloat = 420

    private let panel: NSPanel
    private let model = GlanceModel()

    private(set) var isExpanded = false

    init() {
        let screen = NSScreen.main!.visibleFrame
        let frame = NSRect(x: screen.maxX - Self.collapsedWidth,
                           y: screen.minY,
                           width: Self.collapsedWidth,
                           height: screen.height)

        panel = NSPanel(contentRect: frame,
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
        panel.becomesKeyOnlyIfNeeded = true

        model.onToggle = { [weak self] in self?.toggle() }

        let host = NSHostingView(rootView: RootView(model: model))
        host.frame = NSRect(origin: .zero, size: frame.size)
        panel.contentView = host
    }

    func show() {
        panel.orderFrontRegardless()
    }

    func toggle() {
        isExpanded ? collapse() : expand()
    }

    func expand() {
        guard !isExpanded else { return }
        isExpanded = true
        model.isExpanded = true
        animate(width: Self.expandedWidth)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.beginAnalysis()
    }

    func collapse() {
        guard isExpanded else { return }
        isExpanded = false
        model.isExpanded = false
        animate(width: Self.collapsedWidth)
    }

    private func animate(width: CGFloat) {
        guard let screen = panel.screen ?? NSScreen.main else { return }
        let vis = screen.visibleFrame
        let target = NSRect(x: vis.maxX - width, y: vis.minY, width: width, height: vis.height)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.32
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(target, display: true)
        }
    }
}
