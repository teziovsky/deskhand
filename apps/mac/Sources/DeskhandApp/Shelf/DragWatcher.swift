import AppKit

/// A drag in another app that the shelf could take.
struct DragInfo: Equatable {
    /// AppKit screen coordinates.
    let pointer: CGPoint
    /// The app that owns the window the drag started in (the frontmost app as a fallback).
    let sourceBundleID: String?
    let fn: Bool
}

/// Notices drags in other apps without any permission: global mouse monitors, plus the drag
/// pasteboard's change count, which only moves when a real drag session starts.
final class DragWatcher {
    enum Event {
        case down(CGPoint)
        case dragged(CGPoint, fn: Bool)
        case up
    }

    var onStart: (DragInfo) -> Void = { _ in }
    /// Pointer and whether fn is held, for every move of a started drag.
    var onMove: (CGPoint, Bool) -> Void = { _, _ in }
    var onEnd: () -> Void = {}

    private let changeCount: () -> Int
    private let types: () -> [NSPasteboard.PasteboardType]
    private let windowOwner: (CGPoint) -> String?
    private let frontmost: () -> String?
    /// Where the button went down and which app was in front then; who owns the window there is only
    /// looked up (a list of every window on screen) once a drag really starts, not on every click.
    private var pointerAtDown = CGPoint.zero
    private var frontmostAtDown: String?
    private var sourceOfDrag: String??
    private let ownBundleID: String
    private var countAtDown: Int?
    private var state = State.idle
    private var monitor: Any?
    private var pollTask: Task<Void, Never>?
    private var lastPolled: (CGPoint, Bool)?

    private enum State { case idle, watching, started, ignored }

    init(
        changeCount: @escaping () -> Int = { NSPasteboard(name: .drag).changeCount },
        types: @escaping () -> [NSPasteboard.PasteboardType] = { NSPasteboard(name: .drag).types ?? [] },
        windowOwner: @escaping (CGPoint) -> String? = DragWatcher.windowOwnerBundleID(at:),
        frontmost: @escaping () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier },
        ownBundleID: String = Bundle.main.bundleIdentifier ?? "com.teziovsky.deskhand"
    ) {
        self.changeCount = changeCount
        self.types = types
        self.windowOwner = windowOwner
        self.frontmost = frontmost
        self.ownBundleID = ownBundleID
    }

    func start() {
        guard monitor == nil else { return }
        let events: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        monitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] event in
            let pointer = NSEvent.mouseLocation
            let fn = event.modifierFlags.contains(.function)
            let type = event.type
            MainActor.assumeIsolated {
                switch type {
                case .leftMouseDown: self?.handle(.down(pointer))
                // Until a drag has started the poll looks for it (every 40 ms); every single mouse move
                // asking the drag pasteboard would be far more often than that.
                case .leftMouseDragged: if self?.state == .started { self?.handle(.dragged(pointer, fn: fn)) }
                case .leftMouseUp: self?.handle(.up)
                default: break
                }
            }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    func handle(_ event: Event) {
        switch event {
        case .down(let pointer):
            // A mouse-up we never saw: end that drag first.
            if state == .started { onEnd() }
            countAtDown = changeCount()
            pointerAtDown = pointer
            frontmostAtDown = frontmost()
            sourceOfDrag = nil
            state = .watching
            lastPolled = nil
            startPolling()
        case .dragged(let pointer, let fn):
            dragged(to: pointer, fn: fn)
        case .up:
            if state == .started { onEnd() }
            state = .idle
            countAtDown = nil
            pollTask?.cancel()
            pollTask = nil
        }
    }

    /// While the button is down: WebKit (Safari, Mail) starts its drag late and then no more mouse events
    /// reach a global monitor, so the drag pasteboard and the pointer are also checked by polling.
    func poll(pointer: CGPoint, fn: Bool, buttonDown: Bool) {
        guard buttonDown else {
            if state != .idle { handle(.up) }
            return
        }
        if let last = lastPolled, last.0 == pointer, last.1 == fn, state == .started { return }
        lastPolled = (pointer, fn)
        dragged(to: pointer, fn: fn)
    }

    private func startPolling() {
        // Only in the running app (the monitor is on); tests call `poll` themselves.
        guard monitor != nil else { return }
        pollTask?.cancel()
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(40))
                guard let self, !Task.isCancelled, state == .watching || state == .started else { return }
                poll(pointer: NSEvent.mouseLocation, fn: NSEvent.modifierFlags.contains(.function),
                     buttonDown: NSEvent.pressedMouseButtons & 1 != 0)
            }
        }
    }

    private func dragged(to pointer: CGPoint, fn: Bool) {
        switch state {
        case .watching:
            guard let countAtDown, changeCount() != countAtDown else { return }
            let source = sourceOfDrag ?? (windowOwner(pointerAtDown) ?? frontmostAtDown)
            sourceOfDrag = .some(source)
            let accepted = Set(ShelfDropContainer.acceptedTypes)
            let current = types()
            // Safari (WebKit) clears the drag pasteboard first and fills it a moment later: wait for it.
            guard !current.isEmpty || source == ownBundleID else { return }
            guard source != ownBundleID, current.contains(where: accepted.contains) else {
                state = .ignored
                return
            }
            state = .started
            onStart(DragInfo(pointer: pointer, sourceBundleID: source, fn: fn))
        case .started:
            onMove(pointer, fn)
        case .idle, .ignored:
            break
        }
    }

    /// The app owning the topmost window under `point` (AppKit coordinates), nil when there is none. Window
    /// owners are readable without Screen Recording; menu bar popovers and panels that never activate their
    /// app are found too.
    nonisolated static func windowOwnerBundleID(at point: CGPoint) -> String? {
        let height = NSScreen.screens.first?.frame.height ?? 0
        let cgPoint = CGPoint(x: point.x, y: height - point.y)
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        for window in windows {
            guard let bounds = window[kCGWindowBounds as String] as? [String: CGFloat],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary), rect.contains(cgPoint),
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { continue }
            if let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier { return id }
        }
        return nil
    }
}
