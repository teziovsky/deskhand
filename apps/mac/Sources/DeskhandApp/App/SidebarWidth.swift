import AppKit

/// SwiftUI's `navigationSplitViewColumnWidth` is ignored when a `NavigationSplitView` lives in a hand-made
/// window (the sidebar stays at its default 140 pt minimum, which cuts "Window Switcher"), so the split view
/// controller AppKit builds underneath is set directly.
enum SidebarWidth {
    /// False when the view holds no split view controller (yet).
    @discardableResult
    static func apply(in view: NSView, min: CGFloat, ideal: CGFloat, max: CGFloat) -> Bool {
        guard let split = splitView(in: view), let controller = split.delegate as? NSSplitViewController,
              let sidebar = controller.splitViewItems.first else { return false }
        sidebar.minimumThickness = min
        sidebar.maximumThickness = max
        // Call after the window's first layout: before it the content column is 0 pt wide and the divider
        // cannot take room from it.
        split.setPosition(ideal, ofDividerAt: 0)
        return true
    }

    private static func splitView(in view: NSView) -> NSSplitView? {
        if let split = view as? NSSplitView { return split }
        for subview in view.subviews {
            if let split = splitView(in: subview) { return split }
        }
        return nil
    }
}
