import AppKit
import Observation
import DeskhandCore

/// How the panel comes and goes.
enum PresentationStyle: Equatable, CustomStringConvertible {
    /// `at`: open with the panel's top-left near this point (appear "at the pointer").
    case floating(FloatingAnimation, at: CGPoint?)
    case edge(ShelfEdge)

    var description: String {
        switch self {
        case .edge(let edge): "edge(\(edge.rawValue))"
        case .floating(let animation, let point):
            "floating(\(animation.rawValue), at: \(point.map { "(\($0.x), \($0.y))" } ?? "nil"))"
        }
    }
}

/// Decides when the shelf shows and why: the user asked, a drag wants it, or it holds items.
/// There is no close button; the shelf is there while it holds files, and an empty
/// shelf goes once the pointer leaves it. The panel controller only carries out `present` / `dismiss`.
@Observable final class ShelfPresenter {
    enum Reason { case user, drag, items }

    struct Driver {
        var present: (PresentationStyle) -> Void
        var dismiss: (PresentationStyle) -> Void
    }

    private(set) var isShown = false
    private(set) var reason: Reason?
    var shownForDrag: Bool { isShown && reason == .drag }

    @ObservationIgnored private let model: ShelfModel
    @ObservationIgnored private(set) var settings: ShelfSettings
    @ObservationIgnored private let driver: Driver
    @ObservationIgnored private let screen: (CGPoint) -> CGRect
    @ObservationIgnored private let after: (TimeInterval, @escaping @MainActor () -> Void) -> Void
    @ObservationIgnored private var shownStyle: PresentationStyle?
    @ObservationIgnored private var drag: (info: DragInfo, fn: Bool, counter: Int)?
    @ObservationIgnored private var pointerInside = false
    /// Hidden with the shortcut or Esc: stays hidden until something is added or it is shown again.
    @ObservationIgnored private var dismissedByUser = false

    init(
        model: ShelfModel, settings: ShelfSettings, driver: Driver,
        screen: @escaping (CGPoint) -> CGRect,
        after: @escaping (TimeInterval, @escaping @MainActor () -> Void) -> Void = { delay, work in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(delay))
                work()
            }
        }
    ) {
        self.model = model
        self.settings = settings
        self.driver = driver
        self.screen = screen
        self.after = after
    }

    // MARK: User

    func toggle() {
        if isShown { dismiss() } else { show(reason: .user) }
    }

    /// The shortcut or Esc.
    func dismiss() {
        guard isShown else { return }
        dismissedByUser = true
        hide()
    }

    func show(reason: Reason, pointer: CGPoint? = nil) {
        if reason != .items { dismissedByUser = false }
        if isShown {
            if reason != .drag { self.reason = persistentReason }
            return
        }
        let style = style(for: reason, pointer: pointer)
        // State first: presenting can save the model, which calls back into `contentsChanged`.
        shownStyle = style
        isShown = true
        self.reason = reason
        driver.present(style)
    }

    func hide() {
        guard isShown, let shownStyle else { return }
        driver.dismiss(shownStyle)
        self.shownStyle = nil
        isShown = false
        reason = nil
        pointerInside = false
    }

    // MARK: Pointer

    /// Where the pointer really is (no enter/exit events arrive during a drag session).
    func syncPointer(_ inside: Bool) {
        pointerInside = isShown && inside
    }

    func pointerEntered() {
        if isShown { pointerInside = true }
    }

    /// An empty shelf goes once the pointer leaves it (not while a drag is still on its way).
    func pointerLeft() {
        pointerInside = false
        if isShown, model.isEmpty, drag == nil, settings.hideEmptyOnPointerLeave { hide() }
    }

    // MARK: Contents

    /// A drop on the shelf was accepted (promised files may still be on their way): keep it.
    func dropAccepted() {
        if isShown { reason = persistentReason }
    }

    /// Items arrived (drop, Service, menu bar icon, clipboard): show and keep the shelf.
    func itemsAdded() {
        dismissedByUser = false
        show(reason: persistentReason)
    }

    /// The shelf is there while it holds items; emptied, it goes (once the pointer is off it).
    func contentsChanged() {
        if model.isEmpty, isShown, drag == nil, !pointerInside, settings.hideEmptyOnPointerLeave {
            hide()
        } else if !model.isEmpty, !isShown, drag == nil, !dismissedByUser {
            show(reason: .items)
        }
    }

    // MARK: Drags

    func dragStarted(_ info: DragInfo) {
        drag = (info, info.fn, model.changeCounter)
        if wants(pointer: info.pointer, fn: info.fn) { show(reason: .drag, pointer: info.pointer) }
    }

    func dragMoved(to pointer: CGPoint, fn: Bool) {
        guard let current = drag else { return }
        let fnChanged = fn != current.fn
        drag?.fn = fn
        let want = wants(pointer: pointer, fn: fn)
        if want, !isShown {
            show(reason: .drag, pointer: pointer)
        } else if fnChanged, !want, shownForDrag {
            hide()
        }
    }

    /// Hides a shelf that came for this drag if nothing was dropped (after a moment, so a drop can land).
    func dragEnded() {
        guard let current = drag else { return }
        drag = nil
        guard shownForDrag else { return }
        after(0.3) { [weak self] in
            // A newer drag owns the shelf now.
            guard let self, drag == nil, shownForDrag else { return }
            guard model.changeCounter == current.counter else {
                reason = persistentReason
                return
            }
            if !model.isEmpty {
                reason = .items
            } else if pointerInside {
                reason = .user  // goes when the pointer leaves
            } else {
                hide()
            }
        }
    }

    // MARK: Settings

    /// The Preview button: plays the floating animation (hiding first when the shelf is open).
    func preview() {
        guard settings.mode == .floating else { return }
        guard isShown else { return show(reason: .user) }
        hide()
        after(0.35) { [weak self] in self?.show(reason: .user) }
    }

    func settingsChanged(_ new: ShelfSettings) {
        let restyle = new.mode != settings.mode || new.edge != settings.edge
            || new.floatingAnimation != settings.floatingAnimation
        let wasShown = isShown
        let previousReason = reason
        settings = new
        guard restyle, wasShown else { return contentsChanged() }
        hide()
        // The new style comes once the old one has gone (its exit animation takes up to 0.28 s).
        after(0.35) { [weak self] in
            guard let self, !isShown else { return }
            show(reason: previousReason ?? .user)
        }
    }

    // MARK: Private

    private var persistentReason: Reason { .items }

    /// Whether the shelf would come for the current drag with the pointer here (the notch lights up then).
    func wantsShelf(at pointer: CGPoint, fn: Bool) -> Bool {
        drag != nil && wants(pointer: pointer, fn: fn)
    }

    /// Whether the notch should take drops during the current drag (it follows Appear while dragging).
    func notchOffered(fn: Bool) -> Bool {
        DragDecision.notchOffered(settings: settings, sourceIgnored: sourceIgnored, fnHeld: fn)
    }

    private var sourceIgnored: Bool {
        drag?.info.sourceBundleID.map { id in settings.ignoredApps.contains { $0.bundleID == id } } ?? false
    }

    private func wants(pointer: CGPoint, fn: Bool) -> Bool {
        let ignored = sourceIgnored
        let strip = settings.mode == .edge ? DragDecision.edgeStrip(edge: settings.edge, screen: screen(pointer)) : nil
        return DragDecision.shouldShow(
            settings: settings, sourceIgnored: ignored, fnHeld: fn, pointer: pointer, edgeRegion: strip)
    }

    private func style(for reason: Reason, pointer: CGPoint?) -> PresentationStyle {
        switch settings.mode {
        case .edge:
            return .edge(settings.edge)
        case .floating:
            let atPointer = reason == .drag && settings.appearWhileDragging == .atPointer ? pointer : nil
            return .floating(settings.floatingAnimation, at: atPointer)
        }
    }
}
