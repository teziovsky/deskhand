import AppKit
import Observation

/// What a drag over the panel looks like right now, shared by the drop container and the views.
@Observable final class ShelfDropState {
    /// A drag the shelf would accept is over the panel: the whole panel is highlighted.
    var isTargeted = false
    /// The tile a drop would combine with (it gets an accent ring).
    var combineTarget: UUID?
    /// Settings › Shelf › Dragging out: Always copy.
    @ObservationIgnored var dragOutCopiesOnly = false
    /// The tile under the pointer: it shows its lock and X buttons.
    var hoveredTile: UUID?
    /// Tile frames in the panel's top-left coordinates, reported by the grid.
    @ObservationIgnored var tileFrames: [UUID: CGRect] = [:]
    /// The visible part of the grid: tiles scrolled past it can still report frames under the header.
    @ObservationIgnored var gridViewport: CGRect?
    /// Told when a drop on the panel was accepted, so a shelf shown for the drag stays.
    @ObservationIgnored var onDropAccepted: () -> Void = {}
    /// The tiles being dragged, when the drag started on this shelf.
    @ObservationIgnored var draggedEntries: [UUID] = []

    /// The tile under `point`, among the tiles the panel shows now (frames of removed tiles linger).
    func tile(at point: CGPoint, among current: Set<UUID>) -> UUID? {
        if let gridViewport, !gridViewport.contains(point) { return nil }
        return tileFrames.first { current.contains($0.key) && $0.value.contains(point) }?.key
    }
}

/// The panel's content view: the whole panel accepts drops. Dropping on a tile combines into a
/// stack; anywhere else adds a new item. Dragging a tile onto another tile merges them.
final class ShelfDropContainer: NSView {
    static let acceptedTypes: [NSPasteboard.PasteboardType] =
        [.fileURL, .URL, .png, .tiff, DropImporter.jpeg, DropImporter.heic, .string] + DropImporter.promiseTypes

    private let model: ShelfModel
    private let state: ShelfDropState

    init(model: ShelfModel, state: ShelfDropState) {
        self.model = model
        self.state = state
        super.init(frame: .zero)
        registerForDraggedTypes(Self.acceptedTypes)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// AppKit reads this off the main thread: a drag of many items maps their frames concurrently.
    nonisolated override var isFlipped: Bool { true }

    /// The pointer came onto the panel (true) or left it (false); the panel never activates the app.
    var onPointer: (Bool) -> Void = { _ in }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        onPointer(true)
        hover(event)
    }

    override func mouseExited(with event: NSEvent) {
        onPointer(false)
        if state.hoveredTile != nil { state.hoveredTile = nil }
    }

    /// The tile under the pointer shows its lock and X (per-tile tracking areas get no events here).
    override func mouseMoved(with event: NSEvent) { hover(event) }

    /// After the panel or its items move under a still pointer, the hovered tile is found again.
    func refreshHover() {
        guard let window else { return }
        let location = window.mouseLocationOutsideOfEventStream
        guard bounds.contains(convert(location, from: nil)) else {
            if state.hoveredTile != nil { state.hoveredTile = nil }
            // The panel shrank from under a still pointer: no exit event comes, so say it left.
            onPointer(false)
            return
        }
        hover(at: location)
    }

    private func hover(_ event: NSEvent) { hover(at: event.locationInWindow) }

    private func hover(at locationInWindow: CGPoint) {
        let point = convert(locationInWindow, from: nil)
        var tile = state.tile(at: point, among: Set(model.tileIDs))
        // Keep the hovered tile while the pointer is just outside it, on its buttons' larger hit areas.
        if tile == nil, let current = state.hoveredTile,
           state.tileFrames[current]?.insetBy(dx: -10, dy: -10).contains(point) == true {
            tile = current
        }
        if state.hoveredTile != tile { state.hoveredTile = tile }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        update(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        update(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        reset()
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        reset()
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let target = target(for: sender)
        if !state.draggedEntries.isEmpty {
            guard model.expandedStack == nil, let target, !state.draggedEntries.contains(target) else { return false }
            return model.merge(state.draggedEntries, into: target)
        }
        let accepted = if let target {
            model.combine(from: sender.draggingPasteboard, into: target)
        } else {
            model.add(from: sender.draggingPasteboard)
        }
        if accepted { state.onDropAccepted() }
        return accepted
    }

    private func update(_ sender: NSDraggingInfo) -> NSDragOperation {
        let target = target(for: sender)
        if !state.draggedEntries.isEmpty {
            // Inside the shelf only a drop on another tile does something (it merges them).
            let merges = model.expandedStack == nil && target.map { !state.draggedEntries.contains($0) } == true
            set(targeted: false, combine: merges ? target : nil)
            return merges ? .move : []
        }
        set(targeted: true, combine: target)
        return .copy
    }

    /// The tile under the pointer; while a stack is open every drop goes into it.
    private func target(for sender: NSDraggingInfo) -> UUID? {
        if let expanded = model.expandedStack { return expanded }
        return state.tile(at: convert(sender.draggingLocation, from: nil), among: Set(model.tileIDs))
    }

    private func set(targeted: Bool, combine: UUID?) {
        if state.isTargeted != targeted { state.isTargeted = targeted }
        if state.combineTarget != combine { state.combineTarget = combine }
    }

    private func reset() {
        set(targeted: false, combine: nil)
    }
}
