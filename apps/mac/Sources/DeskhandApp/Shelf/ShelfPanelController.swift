import AppKit
import Observation
import Quartz
import SwiftUI
import DeskhandCore

/// A floating panel that never activates the app but can take keys (Space, ⌫) when clicked.
final class ShelfPanel: NSPanel {
    /// Returns true when the shelf handled the key.
    var onKey: (NSEvent) -> Bool = { _ in false }
    var quickLook: ShelfQuickLook?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        if !onKey(event) { super.keyDown(with: event) }
    }

    // Quick Look calls these on the main thread.
    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        MainActor.assumeIsolated { quickLook != nil }
    }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated { quickLook?.begin(panel!) }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated { panel?.dataSource = nil }
    }
}

/// Carries out the presenter's decisions: places the panel (floating or at an edge) and animates it.
final class ShelfPanelController: NSObject, NSWindowDelegate {
    /// The close button and Esc ask the presenter, which owns "shown".
    var onCloseRequest: () -> Void = {}
    /// The pointer came onto the shelf (true) or left it (false).
    var onPointer: (Bool) -> Void = { _ in }

    /// Whether the pointer is over the shown shelf now (tracking events stop during a drag session).
    var isPointerOver: Bool {
        guard let panel, isShowing else { return false }
        return panel.frame.contains(NSEvent.mouseLocation)
    }
    /// Where a floating shelf with files goes (Settings › Shelf).
    private(set) var floatingPosition = FloatingPosition.topRight
    /// The floating shelf sits in its corner and keeps to it as it grows; the user dragging it ends that.
    private var cornerAnchored = false
    /// The floating shelf opened empty by the pointer; its first file sends it to the corner.
    private var placedNearPointer = false
    /// Frame animations in flight: their moves are not the user's.
    private var automaticMoves = 0

    // Following the pointer between screens.
    /// The visible area of the screen the shelf is on.
    var hostScreen: CGRect?
    var lastStyle: PresentationStyle?
    var pointerMonitors: [Any] = []
    var followTask: Task<Void, Never>?
    /// Moving to another screen: the exit and entrance are the controller's own.
    var relocating = false
    /// Bumped when the presenter shows or hides the shelf during a move: the move's own entrance is off.
    var relocation = 0
    /// Settings › Shelf: follow the pointer's screen (else the menu bar screen); dock by dragging.
    var followsPointer = true
    var docksByDragging = true

    // Docking.
    /// The floating shelf was dropped against a screen edge.
    var onDock: (ShelfEdge) -> Void = { _ in }
    /// The docked shelf was pulled away from its edge.
    var onUndock: () -> Void = {}
    var dockCandidate: ShelfEdge?
    var dockWatch: Task<Void, Never>?
    let dockPreview = DockPreviewWindow()
    /// Where an undocked shelf's top-left goes when it next shows floating.
    var undockedTopLeft: CGPoint?
    var undockStart: (pointer: CGPoint, frame: CGRect)?

    /// A drop on the panel was accepted.
    var onDropAccepted: () -> Void {
        get { dropState.onDropAccepted }
        set { dropState.onDropAccepted = newValue }
    }
    private let model: ShelfModel
    /// Internal for the docking extension (its own file).
    let presentation = ShelfPresentation()
    private let dropState = ShelfDropState()
    private lazy var quickLook = ShelfQuickLook(model: model)
    private lazy var contextMenu = ShelfContextMenu(model: model,
        quickLook: { [weak self] in self?.quickLook.toggle() })
    private(set) var panel: ShelfPanel?
    private var hosting: NSHostingController<ShelfPanelView>?
    private var sizeObservation: NSKeyValueObservation?
    private var saveFrameTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    /// True while the controller itself moves the panel, so only the user's moves are remembered.
    var placing = false
    /// True while the exit animation runs: the panel is still on screen but on its way out.
    private var dismissing = false
    var isShowing: Bool { panel?.isVisible == true && !dismissing }
    private var observers: [NSObjectProtocol] = []

    init(model: ShelfModel) {
        self.model = model
        super.init()
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.screensChanged() } })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.model.refreshMissing() } })
    }

    // MARK: Present and dismiss

    func present(_ style: PresentationStyle) {
        if relocating {
            // The presenter decided anew while the shelf was between screens: this is where it shows.
            relocating = false
            relocation += 1
        }
        hideTask?.cancel()
        if dismissing {
            // Coming back mid-exit (or in another style): start from scratch, not from a half-gone panel.
            panel?.orderOut(nil)
            dismissing = false
        }
        model.refreshMissing()
        let panel = self.panel ?? makePanel()
        // The shelf shows on the screen with the pointer, and follows it to another one.
        hostScreen = placementScreen()
        lastStyle = style
        if followsPointer { startFollowingPointer() }
        presentation.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        switch style {
        case .floating(let animation, let point):
            presentFloating(panel, animation: animation, at: point)
        case .edge(let edge):
            presentEdge(panel, edge: edge)
        }
    }

    func dismiss(_ style: PresentationStyle) {
        if relocating, !isShowing {
            // Hidden while it leaves the old screen (the move's own exit is under way): it must not come back
            // on the new one.
            relocating = false
            relocation += 1
            stopFollowingPointer()
            return
        }
        guard let panel, isShowing else { return }
        dismissing = true
        if !relocating { stopFollowingPointer() }
        switch style {
        case .floating(let animation, _):
            let (curve, duration) = presentation.reduceMotion
                ? (Animation.easeOut(duration: ShelfAnimationCurves.reducedMotionFade),
                    ShelfAnimationCurves.reducedMotionFade)
                : ShelfAnimationCurves.floatingOut(animation)
            withAnimation(curve) { presentation.shown = false }
            orderOut(panel, after: duration)
        case .edge(let edge):
            if presentation.reduceMotion {
                withAnimation(.easeOut(duration: ShelfAnimationCurves.reducedMotionFade)) { presentation.shown = false }
                orderOut(panel, after: ShelfAnimationCurves.reducedMotionFade)
                return
            }
            // The content slides out inside the window, which stays on its screen: the window's edge is
            // the screen's edge, so the shelf goes there and never shows on the next monitor.
            _ = edge
            withAnimation(ShelfAnimationCurves.edgeOut.animation) { presentation.shown = false }
            orderOut(panel, after: ShelfAnimationCurves.edgeOut.duration)
        }
    }

    private func presentFloating(_ panel: ShelfPanel, animation: FloatingAnimation, at point: CGPoint?) {
        let wasVisible = panel.isVisible
        presentation.layout = .floating
        presentation.animation = animation
        let size = fittingSize(panel)
        // Empty, it opens by the pointer; with files, in its corner.
        let pointer = NSEvent.mouseLocation
        let frame: CGRect
        let undockedAt = undockedTopLeft
        undockedTopLeft = nil
        if let topLeft = undockedAt {
            // Pulled off its edge: it floats where it was let go.
            let main = NSScreen.screens.first?.visibleFrame ?? screens.first ?? .zero
            frame = FloatingPlacement.clamp(
                CGRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height),
                to: screens, main: main)
        } else if let point {
            frame = atPointerFrame(point, size: size)
        } else if model.isEmpty {
            frame = atPointerFrame(pointer, size: size)
        } else if floatingPosition == .lastPosition {
            frame = placedFrame(size: size)
        } else {
            frame = FloatingPlacement.cornerFrame(size: size, position: floatingPosition, screen: placementScreen())
        }
        if !wasVisible {
            let undocked = undockedAt != nil
            placedNearPointer = model.isEmpty && !undocked
            cornerAnchored = !model.isEmpty && point == nil && floatingPosition != .lastPosition && !undocked
            withTransaction(Transaction(animation: nil)) { presentation.shown = false }
            placing = true
            panel.setFrame(frame, display: false)
            placing = false
            presentation.anchor = anchor(for: NSEvent.mouseLocation, in: frame)
            panel.orderFrontRegardless()
        }
        let (curve, _) = presentation.reduceMotion
            ? (Animation.easeOut(duration: ShelfAnimationCurves.reducedMotionFade), 0)
            : ShelfAnimationCurves.floatingIn(animation)
        withAnimation(curve) { presentation.shown = true }
    }

    private func presentEdge(_ panel: ShelfPanel, edge: ShelfEdge) {
        presentation.layout = .edge(edge)
        let frames = edgeFrames(edge: edge, size: fittingSize(panel))
        placing = true
        defer { placing = false }
        if presentation.reduceMotion {
            withTransaction(Transaction(animation: nil)) { presentation.shown = false }
            panel.setFrame(frames.shown, display: false)
            panel.orderFrontRegardless()
            withAnimation(.easeOut(duration: ShelfAnimationCurves.reducedMotionFade)) { presentation.shown = true }
            return
        }
        if !panel.isVisible {
            withTransaction(Transaction(animation: nil)) { presentation.shown = false }
        }
        panel.setFrame(frames.shown, display: false)
        panel.orderFrontRegardless()
        withAnimation(ShelfAnimationCurves.edgeIn.animation) { presentation.shown = true }
    }

    private func orderOut(_ panel: ShelfPanel, after delay: TimeInterval) {
        hideTask = Task { [weak self, weak panel] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            panel?.orderOut(nil)
            self?.dismissing = false
        }
    }

    /// The panel's size for the current layout, before it is shown.
    private func fittingSize(_ panel: ShelfPanel) -> CGSize {
        hosting?.view.layoutSubtreeIfNeeded()
        let size = hosting?.sizeThatFits(in: CGSize(width: 10_000, height: 10_000)) ?? panel.frame.size
        return size.width > 0 && size.height > 0 ? size : panel.frame.size
    }

    private func edgeFrames(edge: ShelfEdge, size: CGSize) -> (shown: CGRect, hidden: CGRect) {
        let screen = hostScreen ?? NSScreen.screens.first?.visibleFrame ?? .zero
        return EdgePlacement.frames(edge: edge, size: size, screen: screen)
    }

    private func makePanel() -> ShelfPanel {
        let hosting = NSHostingController(rootView: ShelfPanelView(
            model: model, presentation: presentation, dropState: dropState,
            menu: { [weak self] tile in self?.contextMenu.menu(for: tile) },
            undockDrag: { [weak self] dragging in
                if dragging { self?.undockDragChanged() } else { self?.undockDragEnded() }
            }))
        hosting.sizingOptions = [.preferredContentSize]
        hosting.view.autoresizingMask = [.width, .height]
        let container = ShelfDropContainer(model: model, state: dropState)
        container.onPointer = { [weak self] in self?.onPointer($0) }
        let panel = ShelfPanel(
            contentRect: NSRect(origin: .zero, size: CGSize(width: 360, height: 200)),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = container
        hosting.view.frame = container.bounds
        container.addSubview(hosting.view)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = false
        panel.delegate = self
        panel.quickLook = quickLook
        panel.onKey = { [weak self] event in self?.handleKey(event) ?? false }
        // The SwiftUI content decides the size.
        sizeObservation = hosting.observe(\.preferredContentSize, options: [.new]) { [weak self] hosting, _ in
            MainActor.assumeIsolated {
                let size = hosting.preferredContentSize
                guard size.width > 0, size.height > 0 else { return }
                self?.contentSizeChanged(size)
            }
        }
        self.hosting = hosting
        self.panel = panel
        return panel
    }

    /// Space previews, ⌫ removes, ↩ opens, ⌘↩ reveals, ⌘A selects all, Esc closes a stack or the shelf.
    private func handleKey(_ event: NSEvent) -> Bool {
        let command = event.modifierFlags.contains(.command)
        switch (Int(event.keyCode), command) {
        case (49, false):
            quickLook.toggle()
        case (51, false), (117, false):
            model.removeSelection()
        case (36, false), (76, false):
            model.open(model.selection)
        case (36, true):
            model.reveal(model.selection)
        case (0, true):
            model.selection = Set(model.tileIDs)
        case (53, _):
            if model.expandedStack != nil { model.expandedStack = nil } else { onCloseRequest() }
        default:
            return false
        }
        return true
    }

    private var screens: [CGRect] { NSScreen.screens.map(\.visibleFrame) }
    private var arrangement: String { FloatingPlacement.arrangementKey(NSScreen.screens.map(\.frame)) }

    private func placedFrame(size: CGSize) -> CGRect {
        let main = NSScreen.screens.first?.visibleFrame ?? screens.first ?? .zero
        guard let saved = model.floatingFrame(for: arrangement) else {
            return FloatingPlacement.defaultFrame(size: size, main: main)
        }
        // Keep the remembered top-left corner; the size follows the content.
        var frame = CGRect(x: saved.minX, y: saved.maxY - size.height, width: size.width, height: size.height)
        // Remembered on another screen than the pointer's: the same place on this one.
        let savedScreen = screen(at: CGPoint(x: saved.midX, y: saved.midY))
        if let host = hostScreen, savedScreen != host {
            frame = FloatingPlacement.moved(frame, from: savedScreen, to: host)
        }
        return FloatingPlacement.clamp(frame, to: screens, main: main)
    }

    /// Floating: grows downwards from the top edge and stays on screen. Edge: stays centred on its edge.
    private func contentSizeChanged(_ size: CGSize) {
        guard let panel, !dismissing else { return }
        placing = true
        defer { placing = false }
        let target: CGRect
        switch presentation.layout {
        case .edge(let edge):
            guard panel.isVisible else { return }
            target = edgeFrames(edge: edge, size: size).shown
        case .floating:
            if placedNearPointer, !model.isEmpty, floatingPosition != .lastPosition {
                placedNearPointer = false
                cornerAnchored = true
            }
            if cornerAnchored {
                // In its corner it stays there as it grows (a bottom corner grows upwards).
                target = FloatingPlacement.cornerFrame(
                    size: size, position: floatingPosition,
                    screen: screen(at: CGPoint(x: panel.frame.midX, y: panel.frame.midY)))
            } else {
                let top = panel.frame.maxY
                let grown = CGRect(x: panel.frame.minX, y: top - size.height, width: size.width, height: size.height)
                let main = NSScreen.screens.first?.visibleFrame ?? screens.first ?? grown
                target = FloatingPlacement.clamp(grown, to: screens, main: main)
            }
        }
        // A new item opens the shelf up smoothly but quickly.
        animateFrame(panel, to: target, duration: ShelfAnimationCurves.resize)
    }

    private func screensChanged() {
        guard let panel, isShowing else { return }
        // The screen it was on may be gone, resized or have its Dock elsewhere now.
        hostScreen = placementScreen()
        placing = true
        defer { placing = false }
        switch presentation.layout {
        case .edge(let edge): panel.setFrame(edgeFrames(edge: edge, size: panel.frame.size).shown, display: true)
        case .floating:
            let frame = cornerAnchored
                ? FloatingPlacement.cornerFrame(
                    size: panel.frame.size, position: floatingPosition, screen: screen(at: NSEvent.mouseLocation))
                : placedFrame(size: panel.frame.size)
            panel.setFrame(frame, display: true)
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel, !placing, automaticMoves == 0, presentation.layout == .floating, isShowing else { return }
        // The user moved it: it stays where they put it until it is shown again.
        cornerAnchored = false
        placedNearPointer = false
        trackDocking(panel)
        let frame = panel.frame
        let key = arrangement
        saveFrameTask?.cancel()
        saveFrameTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.model.setFloatingFrame(frame, for: key)
        }
    }
}

// MARK: Floating placement

extension ShelfPanelController {
    /// "At the pointer": top-left 24 pt right of and below the pointer, kept on its screen.
    private func atPointerFrame(_ point: CGPoint, size: CGSize) -> CGRect {
        let main = NSScreen.screens.first?.visibleFrame ?? screens.first ?? .zero
        return FloatingPlacement.nearPointer(point, size: size, screens: screens, main: main)
    }

    /// The floating shelf's first file: from the pointer to its corner, smoothly.
    private func moveToCorner() {
        guard let panel, floatingPosition != .lastPosition else { return }
        placedNearPointer = false
        cornerAnchored = true
        let target = FloatingPlacement.cornerFrame(
            size: panel.frame.size, position: floatingPosition,
            screen: screen(at: CGPoint(x: panel.frame.midX, y: panel.frame.midY)))
        animateFrame(panel, to: target, duration: ShelfAnimationCurves.toCorner)
    }

    func animateFrame(_ panel: ShelfPanel, to target: CGRect, duration: TimeInterval) {
        let container = panel.contentView as? ShelfDropContainer
        guard panel.isVisible, !presentation.reduceMotion, target != panel.frame else {
            placing = true
            panel.setFrame(target, display: true)
            placing = false
            return refreshHoverSoon(container)
        }
        automaticMoves += 1
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
            panel.animator().setFrame(target, display: true)
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                self?.automaticMoves -= 1
                self?.refreshHoverSoon(container)
            }
        }
    }

    /// Items came or went: the tile under the pointer may be another one now, and a floating shelf
    /// that opened empty by the pointer goes to its corner with its first file.
    func contentsChanged() {
        if presentation.layout == .floating, isShowing, !dismissing, placedNearPointer, !model.isEmpty {
            moveToCorner()
        }
        refreshHoverSoon(panel?.contentView as? ShelfDropContainer)
    }

    /// Once SwiftUI has placed the tiles again (their frames update on the next pass).
    private func refreshHoverSoon(_ container: ShelfDropContainer?) {
        Task { @MainActor [weak container] in
            try? await Task.sleep(for: .milliseconds(50))
            container?.refreshHover()
        }
    }
}

// MARK: Settings

extension ShelfPanelController {
    func apply(_ settings: ShelfSettings) {
        itemStyle = settings.itemStyle
        if settings.followPointerScreen != followsPointer {
            followsPointer = settings.followPointerScreen
            if followsPointer, isShowing { startFollowingPointer() } else { stopFollowingPointer() }
            // An open shelf goes to the screen it now belongs on.
            moveToPlacementScreen()
        }
        docksByDragging = settings.dockByDragging
        presentation.showPreviews = settings.showPreviews
        presentation.hoverControls = settings.hoverControls
        presentation.undockable = settings.dockByDragging
        dropState.dragOutCopiesOnly = settings.dragOut == .alwaysCopy
        guard settings.floatingPosition != floatingPosition else { return }
        floatingPosition = settings.floatingPosition
        if presentation.layout == .floating, isShowing, !model.isEmpty, floatingPosition != .lastPosition {
            moveToCorner()
        }
    }

    /// Tiles or a list (Settings › Shelf).
    var itemStyle: ShelfItemStyle {
        get { presentation.itemStyle }
        set {
            guard newValue != presentation.itemStyle else { return }
            presentation.itemStyle = newValue
            // The hosting view does not report this size change itself: fit the panel once SwiftUI has laid out.
            Task { @MainActor [weak self] in
                guard let self, let panel, isShowing else { return }
                contentSizeChanged(fittingSize(panel))
            }
        }
    }
}

extension ShelfPanelController {
    /// Where "Grow from pointer" grows from: the pointer, in the glass's unit space (clamped to it).
    private func anchor(for pointer: CGPoint, in frame: CGRect) -> UnitPoint {
        let glass = frame.insetBy(dx: 20, dy: 20)
        guard glass.width > 0, glass.height > 0 else { return .center }
        let x = min(max((pointer.x - glass.minX) / glass.width, 0), 1)
        let y = min(max((glass.maxY - pointer.y) / glass.height, 0), 1)
        return UnitPoint(x: x, y: y)
    }
}
