import CoreGraphics

/// Docking the floating shelf by dragging it to a screen edge, and pulling a docked one away.
/// AppKit coordinates (origin bottom-left).
public enum Docking {
    /// How close the glass must come to an edge (or how far past it) to dock there.
    public static let reach: CGFloat = 2
    /// How far a docked shelf's header must be pulled from its edge to undock.
    public static let pull: CGFloat = 60

    /// The edge of `screen` (the visible area of the screen with the pointer) that the glass touches; the one it is
    /// further past when it touches two. The top has the menu bar: no dock there.
    /// A glass that is not on this screen at all (dragged to the next monitor) docks nowhere.
    public static func edge(glass: CGRect, screen: CGRect) -> ShelfEdge? {
        guard glass.intersects(screen.insetBy(dx: -reach, dy: -reach)) else { return nil }
        let past: [(ShelfEdge, CGFloat)] = [
            (.left, screen.minX - glass.minX),
            (.right, glass.maxX - screen.maxX),
            (.bottom, screen.minY - glass.minY)
        ]
        return past.filter { $0.1 >= -reach }.max { $0.1 < $1.1 }?.0
    }

    /// Whether a drag of a docked shelf's header by `translation` (AppKit, y up) leaves its edge.
    public static func pulledAway(from edge: ShelfEdge, by translation: CGVector) -> Bool {
        switch edge {
        case .left: translation.dx >= pull
        case .right: -translation.dx >= pull
        case .bottom: translation.dy >= pull
        }
    }
}
