import AppKit
import SwiftUI
import DeskhandCore

/// The shelf is on the screen with the pointer: moved to another screen, it leaves the old one and
/// comes on the new one with its usual animations.
extension ShelfPanelController {
    /// The visible area of the screen under `point` (the main screen's when it is on none).
    func screen(at point: CGPoint) -> CGRect {
        NSScreen.screens.first { $0.frame.contains(point) }?.visibleFrame
            ?? NSScreen.screens.first?.visibleFrame ?? .zero
    }

    /// Where the shelf goes: the pointer's screen, or the menu bar screen when it does not follow.
    func placementScreen() -> CGRect {
        followsPointer ? screen(at: NSEvent.mouseLocation) : NSScreen.screens.first?.visibleFrame ?? .zero
    }

    func startFollowingPointer() {
        guard pointerMonitors.isEmpty else { return }
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved() }
        }) {
            pointerMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.pointerMoved() }
            return event
        }) {
            pointerMonitors.append(local)
        }
    }

    func stopFollowingPointer() {
        pointerMonitors.forEach(NSEvent.removeMonitor)
        pointerMonitors = []
        followTask?.cancel()
        followTask = nil
    }

    private func pointerMoved() {
        // Not while the user drags the shelf itself (docking or undocking) or it is already moving.
        guard isShowing, !relocating, dockWatch == nil, undockStart == nil, let host = hostScreen else { return }
        let target = screen(at: NSEvent.mouseLocation)
        guard target != host else {
            followTask?.cancel()
            followTask = nil
            return
        }
        guard followTask == nil else { return }
        // A moment on the new screen first, so crossing a corner does not bounce the shelf.
        followTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard let self, !Task.isCancelled else { return }
            followTask = nil
            guard screen(at: NSEvent.mouseLocation) == target else { return }
            relocate()
        }
    }

    func moveToPlacementScreen() {
        guard isShowing, !relocating, let host = hostScreen, host != placementScreen() else { return }
        relocate()
    }

    private func relocate() {
        guard let style = lastStyle, isShowing else { return }
        relocating = true
        dismiss(style)
        relocation += 1
        let mine = relocation
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.exitDuration(style, reduceMotion: false) + 0.03))
            // Shown or hidden by the presenter meanwhile: that decision stands.
            guard let self, relocating, relocation == mine else { return }
            relocating = false
            // "At the pointer" comes at the pointer's new place.
            if case .floating(let animation, let point?) = style, point != NSEvent.mouseLocation {
                present(.floating(animation, at: NSEvent.mouseLocation))
            } else {
                present(style)
            }
        }
    }

    static func exitDuration(_ style: PresentationStyle, reduceMotion: Bool) -> TimeInterval {
        if reduceMotion { return ShelfAnimationCurves.reducedMotionFade }
        return switch style {
        case .floating(let animation, _): ShelfAnimationCurves.floatingOut(animation).1
        case .edge: ShelfAnimationCurves.edgeOut.duration
        }
    }
}
