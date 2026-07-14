import AppKit
import SwiftUI

enum PanelSide: String {
    case left, right
}

/// Borderless panels refuse key status by default, which silently kills
/// keyboard input in the chat field — force-allow it.
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Owns the edge-docked NSPanel. Collapsed: a small floating arrow button
/// on either screen edge, draggable anywhere along it. Expanded: a
/// full-height sidebar on that edge. Dragging either state across the
/// screen re-docks it to the nearest edge; position persists.
@MainActor
final class PanelController {
    static let buttonWidth: CGFloat = 26
    static let buttonHeight: CGFloat = 60
    static let minWidth: CGFloat = 320

    private let panel: NSPanel
    let model = CognizeModel()

    private(set) var isExpanded = false
    private var side: PanelSide {
        didSet { UserDefaults.standard.set(side.rawValue, forKey: "panelSide") }
    }
    private var panelWidth: CGFloat {
        didSet { UserDefaults.standard.set(Double(panelWidth), forKey: "panelWidth") }
    }
    private var resizeStartWidth: CGFloat = 0
    private var buttonY: CGFloat {
        didSet { UserDefaults.standard.set(Double(buttonY), forKey: "panelButtonY") }
    }
    private var isProgrammaticMove = false
    private var snapTimer: Timer?

    static var screenFrame: NSRect {
        (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
    }

    init() {
        let defaults = UserDefaults.standard
        side = PanelSide(rawValue: defaults.string(forKey: "panelSide") ?? "") ?? .right
        let savedWidth = defaults.double(forKey: "panelWidth")
        panelWidth = savedWidth > 0 ? savedWidth : 400
        let savedY = defaults.double(forKey: "panelButtonY")
        buttonY = savedY != 0 ? savedY : Self.screenFrame.midY - Self.buttonHeight / 2

        panel = KeyablePanel(contentRect: .zero,
                             styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                             backing: .buffered,
                             defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false

        model.onToggle = { [weak self] in self?.toggle() }
        model.onCycleSize = { [weak self] in self?.cycleSize() }
        model.onResizeBegin = { [weak self] in self?.beginResize() }
        model.onResize = { [weak self] t in self?.resize(translation: t) }
        model.isFullWidth = panelWidth >= Self.screenFrame.width - 4
        model.side = side

        let host = NSHostingView(rootView: RootView(model: model))
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        setFrame(collapsedFrame(), animated: false)

        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification,
                                               object: panel, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.panelDidMove() }
        }
    }

    private func collapsedFrame() -> NSRect {
        let vis = Self.screenFrame
        let y = min(max(buttonY, vis.minY + 8), vis.maxY - Self.buttonHeight - 8)
        let x = side == .right ? vis.maxX - Self.buttonWidth : vis.minX
        return NSRect(x: x, y: y, width: Self.buttonWidth, height: Self.buttonHeight)
    }

    private func expandedFrame() -> NSRect {
        let vis = Self.screenFrame
        let width = min(max(panelWidth, Self.minWidth), vis.width)
        let x = side == .right ? vis.maxX - width : vis.minX
        return NSRect(x: x, y: vis.minY, width: width, height: vis.height)
    }

    private func applyWidth(_ w: CGFloat, animated: Bool) {
        let vis = Self.screenFrame
        panelWidth = min(max(w, Self.minWidth), vis.width)
        model.isFullWidth = panelWidth >= vis.width - 4
        if isExpanded { setFrame(expandedFrame(), animated: animated) }
    }

    /// Button: jump to the next preset width (400 → 640 → full → back).
    func cycleSize() {
        let full = Self.screenFrame.width
        let presets: [CGFloat] = [400, 640, full]
        let next = presets.first { $0 > panelWidth + 8 } ?? presets[0]
        applyWidth(next, animated: true)
    }

    // MARK: Manual drag-resize of the inner edge

    func beginResize() { resizeStartWidth = panelWidth }

    func resize(translation: CGFloat) {
        // Dragging toward the screen centre widens the panel.
        let delta = side == .right ? -translation : translation
        applyWidth(resizeStartWidth + delta, animated: false)
    }

    func show() {
        panel.orderFrontRegardless()
    }

    func toggle() {
        isExpanded ? collapse() : expand()
    }

    /// Voice entry point: open the panel and ask the question.
    func ask(_ question: String, spoken: Bool = false) {
        expand()
        model.send(question, spoken: spoken)
    }

    var onExpand: (() -> Void)?

    func expand() {
        guard !isExpanded else { return }
        isExpanded = true
        model.isExpanded = true
        onExpand?()
        setFrame(expandedFrame(), animated: true)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.panelOpened()
    }

    func collapse() {
        guard isExpanded else { return }
        isExpanded = false
        model.isExpanded = false
        setFrame(collapsedFrame(), animated: true)
    }

    // MARK: Drag re-docking

    /// Fired continuously while the user drags the window; once the mouse
    /// is released, snap to the nearest screen edge and persist.
    private func panelDidMove() {
        guard !isProgrammaticMove else { return }
        snapTimer?.invalidate()
        snapTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
            if NSEvent.pressedMouseButtons == 0 {
                timer.invalidate()
                Task { @MainActor in self?.snapToEdge() }
            }
        }
    }

    private func snapToEdge() {
        let vis = Self.screenFrame
        side = panel.frame.midX < vis.midX ? .left : .right
        model.side = side
        if !isExpanded {
            buttonY = panel.frame.origin.y
        }
        setFrame(isExpanded ? expandedFrame() : collapsedFrame(), animated: true)
    }

    private func setFrame(_ target: NSRect, animated: Bool) {
        isProgrammaticMove = true
        if animated {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.32
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(target, display: true)
            }, completionHandler: { [weak self] in
                Task { @MainActor in self?.isProgrammaticMove = false }
            })
        } else {
            panel.setFrame(target, display: true)
            isProgrammaticMove = false
        }
    }
}
