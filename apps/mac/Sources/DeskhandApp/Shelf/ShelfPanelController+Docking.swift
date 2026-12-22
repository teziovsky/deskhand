import AppKit
import DeskhandCore

// MARK: Docking

extension ShelfPanelController {
    /// The floating shelf is being dragged: against an edge of the menu bar screen it offers to dock there;
    /// let go, it docks.
    func trackDocking(_ panel: ShelfPanel) {
        // Only the user's drag docks: a move macOS makes itself (displays changing) comes without the button.
        guard docksByDragging, dockWatch != nil || NSEvent.pressedMouseButtons & 1 != 0 else { return }
        // The shelf lives on this screen; dragged over another one it has no edge to dock at.
        let screen = placementScreen()
        let onItsScreen = self.screen(at: NSEvent.mouseLocation) == screen
        let edge = onItsScreen ? Docking.edge(glass: panel.frame.insetBy(dx: 20, dy: 20), screen: screen) : nil
        setDockCandidate(edge, panel: panel)
        guard dockWatch == nil else { return }
        // A window drag sends no mouse-up here: watch the button.
        dockWatch = Task { @MainActor [weak self] in
            while NSEvent.pressedMouseButtons & 1 != 0, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(40))
            }
            guard let self else { return }
            dockWatch = nil
            let edge = dockCandidate
            dockCandidate = nil
            dockPreview.hide()
            if let edge { onDock(edge) }
        }
    }

    private func setDockCandidate(_ edge: ShelfEdge?, panel: ShelfPanel) {
        guard edge != dockCandidate else { return }
        dockCandidate = edge
        guard let edge else { return dockPreview.hide() }
        let screen = placementScreen()
        // About where the docked shelf will stand (its exact size comes with its layout).
        let size = edge == .bottom
            ? CGSize(width: min(panel.frame.width * 1.6, screen.width), height: ShelfLayout.tileHeight + 110)
            : CGSize(width: ShelfLayout.tileWidth + 40, height: min(panel.frame.height + 120, screen.height))
        let glass = EdgePlacement.frames(edge: edge, size: size, screen: screen).shown
        dockPreview.show(edge: edge, outline: glass, screen: screen)
    }

    // Undocking: the docked shelf's header is dragged away from its edge.

    func undockDragChanged() {
        guard let panel, case .edge = presentation.layout else { return }
        let pointer = NSEvent.mouseLocation
        let start = undockStart ?? (pointer, panel.frame)
        undockStart = start
        placing = true
        panel.setFrameOrigin(NSPoint(x: start.frame.minX + pointer.x - start.pointer.x,
                                     y: start.frame.minY + pointer.y - start.pointer.y))
        placing = false
    }

    func undockDragEnded() {
        guard let panel, let start = undockStart, case .edge(let edge) = presentation.layout else { return }
        undockStart = nil
        let pointer = NSEvent.mouseLocation
        let moved = CGVector(dx: pointer.x - start.pointer.x, dy: pointer.y - start.pointer.y)
        guard Docking.pulledAway(from: edge, by: moved) else {
            // Not far enough: back to its edge.
            return animateFrame(panel, to: start.frame, duration: ShelfAnimationCurves.resize)
        }
        undockedTopLeft = CGPoint(x: panel.frame.minX, y: panel.frame.maxY)
        onUndock()
    }
}
