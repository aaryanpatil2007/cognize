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

/// Hosting view that accepts the very first click even when its window isn't
/// key — so tapping the collapsed edge tab opens on a single click instead of
/// requiring a focus click first.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Owns the edge-docked NSPanel. Collapsed: a small floating arrow button
/// on either screen edge, draggable anywhere along it. Expanded: a
/// full-height sidebar on that edge. Dragging either state across the
/// screen re-docks it to the nearest edge; position persists.
enum PanelSize: String, CaseIterable {
    case normal, large, full

    /// Target width for a given available screen width (full = the whole width).
    func width(for screenWidth: CGFloat) -> CGFloat {
        switch self {
        case .normal: return 400
        case .large: return 640
        case .full: return screenWidth
        }
    }
    var next: PanelSize {
        let all = PanelSize.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
    var icon: String {
        switch self {
        case .normal: return "arrow.up.left.and.arrow.down.right"
        case .large: return "arrow.up.left.and.arrow.down.right"
        case .full: return "arrow.down.right.and.arrow.up.left"
        }
    }
}

@MainActor
final class PanelController {
    static let buttonWidth: CGFloat = 26
    static let buttonHeight: CGFloat = 60

    private let panel: NSPanel
    let model = CognizeModel()

    private(set) var isExpanded = false
    private var side: PanelSide {
        didSet { UserDefaults.standard.set(side.rawValue, forKey: "panelSide") }
    }
    private var sizeMode: PanelSize {
        didSet { UserDefaults.standard.set(sizeMode.rawValue, forKey: "panelSize") }
    }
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
        sizeMode = PanelSize(rawValue: defaults.string(forKey: "panelSize") ?? "") ?? .normal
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
        model.sizeMode = sizeMode
        model.side = side

        let host = FirstMouseHostingView(rootView: RootView(model: model))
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
        let width = min(sizeMode.width(for: vis.width), vis.width)
        let x = side == .right ? vis.maxX - width : vis.minX
        return NSRect(x: x, y: vis.minY, width: width, height: vis.height)
    }

    /// Cycle Normal → Large → Full and re-frame if open.
    func cycleSize() {
        sizeMode = sizeMode.next
        model.sizeMode = sizeMode
        if isExpanded { setFrame(expandedFrame(), animated: true) }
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
        // Activate FIRST, then make the panel key LAST, so the dashboard
        // window doesn't reclaim keyboard focus (which killed typing).
        NSApp.activate(ignoringOtherApps: true)
        setFrame(expandedFrame(), animated: true)
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [weak self] in self?.panel.makeKey() }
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
