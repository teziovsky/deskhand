import AppKit
import SwiftUI

/// What a drag out of the shelf may do, and what its end means.
nonisolated enum DragOutcome {
    /// Like dragging from Finder: the receiving app decides. Finder moves on the same disk and copies to
    /// another one; ⌘ forces a move, ⌥ a copy, and the pointer shows the badge. The shelf never moves files itself.
    static let outsideOperations: NSDragOperation = [.copy, .move, .generic]

    /// Nothing accepted the drop (Esc, dropped back on the shelf): the item stays.
    static func shouldRemove(operation: NSDragOperation) -> Bool {
        !operation.isEmpty
    }
}

/// Finder-style selection: click selects one, ⌘-click toggles, ⇧-click extends from the last click.
struct ShelfSelection {
    let order: [UUID]
    var selected: Set<UUID> = []
    private var anchor: UUID?

    init(order: [UUID], selected: Set<UUID> = [], anchor: UUID? = nil) {
        self.order = order
        self.selected = selected
        self.anchor = anchor ?? selected.first
    }

    /// What a drag that starts on `pressed` carries: the whole selection (in shelf order) when the
    /// pressed tile is part of it, else just that tile.
    static func dragTiles(pressed: UUID, selection: Set<UUID>, order: [UUID]) -> [UUID] {
        guard selection.contains(pressed) else { return [pressed] }
        return order.filter(selection.contains)
    }

    mutating func click(_ id: UUID, command: Bool, shift: Bool) {
        if command {
            if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
            anchor = id
        } else if shift, let anchor, let from = order.firstIndex(of: anchor), let to = order.firstIndex(of: id) {
            selected = Set(order[min(from, to)...max(from, to)])
        } else {
            selected = [id]
            anchor = id
        }
    }
}

/// Sits on top of a tile and turns mouse input into shelf actions: select, open, reveal, drag out
/// and the right-click menu.
struct ShelfTileInput: NSViewRepresentable {
    let tile: UUID
    let model: ShelfModel
    let dropState: ShelfDropState
    let menu: () -> NSMenu?

    func makeNSView(context: Context) -> ShelfTileInputView {
        ShelfTileInputView(tile: tile, model: model, dropState: dropState, menu: menu)
    }

    func updateNSView(_ view: ShelfTileInputView, context: Context) {
        view.tile = tile
        view.menuProvider = menu
    }
}

final class ShelfTileInputView: NSView, NSDraggingSource {
    var tile: UUID
    var menuProvider: () -> NSMenu?
    private let model: ShelfModel
    private let dropState: ShelfDropState
    private var mouseDownEvent: NSEvent?
    private var draggedTiles: [UUID] = []
    /// The panel and the Space bar previewer keep a selection that started here.
    private static var selectionAnchor: UUID?

    init(tile: UUID, model: ShelfModel, dropState: ShelfDropState, menu: @escaping () -> NSMenu?) {
        self.tile = tile
        self.model = model
        self.dropState = dropState
        menuProvider = menu
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        window?.makeKey()
        let flags = event.modifierFlags
        if event.clickCount == 2 {
            doubleClick(reveal: flags.contains(.command))
            return
        }
        var selection = ShelfSelection(order: model.tileIDs, selected: model.selection, anchor: Self.selectionAnchor)
        // Pressing on an already selected tile keeps the group, so several tiles can be dragged.
        if !(model.selection.contains(tile) && !flags.contains(.command) && !flags.contains(.shift)) {
            selection.click(tile, command: flags.contains(.command), shift: flags.contains(.shift))
            model.selection = selection.selected
        }
        if !flags.contains(.shift) { Self.selectionAnchor = tile }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownEvent else { return }
        let distance = hypot(event.locationInWindow.x - start.locationInWindow.x,
                             event.locationInWindow.y - start.locationInWindow.y)
        guard distance > 3 else { return }
        mouseDownEvent = nil
        beginDrag(with: start)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        window?.makeKey()
        if !model.selection.contains(tile) { model.selection = [tile] }
        return menuProvider()
    }

    private func doubleClick(reveal: Bool) {
        model.doubleClicked(tile, reveal: reveal)
    }

    private func beginDrag(with event: NSEvent) {
        let tiles = ShelfSelection.dragTiles(pressed: tile, selection: model.selection, order: model.tileIDs)
        let urls = model.urls(forTiles: Set(tiles))
        guard !urls.isEmpty else { return }
        let iconSize = NSSize(width: 56, height: 56)
        let origin = convert(event.locationInWindow, from: nil)
        let items = urls.enumerated().map { index, url -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let offset = CGFloat(index) * 4
            item.setDraggingFrame(
                NSRect(x: origin.x - iconSize.width / 2 + offset, y: origin.y - iconSize.height / 2 - offset,
                       width: iconSize.width, height: iconSize.height),
                contents: NSWorkspace.shared.icon(forFile: url.path))
            return item
        }
        draggedTiles = tiles
        dropState.draggedEntries = tiles
        let session = beginDraggingSession(with: items, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .stack
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
        -> NSDragOperation {
        switch context {
        case .withinApplication: .move
        case .outsideApplication: dropState.dragOutCopiesOnly ? .copy : DragOutcome.outsideOperations
        @unknown default: .copy
        }
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dropState.draggedEntries = []
        model.dragEnded(tiles: draggedTiles, operation: operation)
        draggedTiles = []
    }
}
