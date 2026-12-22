import AppKit

/// Lies over the menu bar icon so files can be dropped on it. A status item's window does not pass
/// drops to its delegate (spike 2026-11-29), so this view registers the types itself; it takes the
/// clicks too and hands them to the button, so the menu still opens.
final class StatusItemDropTarget: NSView {
    private let onDrop: (NSPasteboard) -> Bool
    /// Settings › Shelf › Drop on the menu bar icon.
    var isEnabled: () -> Bool = { true }

    init(onDrop: @escaping (NSPasteboard) -> Bool) {
        self.onDrop = onDrop
        super.init(frame: .zero)
        registerForDraggedTypes(ShelfDropContainer.acceptedTypes)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func accept(_ pasteboard: NSPasteboard) -> Bool {
        onDrop(pasteboard)
    }

    override func mouseDown(with event: NSEvent) {
        superview?.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        superview?.rightMouseDown(with: event)
    }

    /// A tile dragged from the shelf itself is not taken (it is already on the shelf).
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource == nil, isEnabled() else { return [] }
        button?.highlight(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        button?.highlight(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        button?.highlight(false)
        return sender.draggingSource == nil && isEnabled() && accept(sender.draggingPasteboard)
    }

    private var button: NSStatusBarButton? { superview as? NSStatusBarButton }
}
