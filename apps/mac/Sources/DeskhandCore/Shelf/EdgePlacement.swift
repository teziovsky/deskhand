import CoreGraphics

/// Frames of the shelf attached to a screen edge (AppKit coordinates, origin bottom-left).
public enum EdgePlacement {
    /// `shown` sits flush with the edge (centred along it); `hidden` is the same frame pushed past the
    /// edge by 115 % of its depth, so it slides in from behind the screen edge.
    public static func frames(edge: ShelfEdge, size: CGSize, screen: CGRect) -> (shown: CGRect, hidden: CGRect) {
        let width = min(size.width, screen.width)
        let height = min(size.height, screen.height)
        switch edge {
        case .right, .left:
            let y = screen.midY - height / 2
            let x = edge == .right ? screen.maxX - width : screen.minX
            let shown = CGRect(x: x, y: y, width: width, height: height)
            let offset = (edge == .right ? 1 : -1) * width * 1.15
            return (shown, shown.offsetBy(dx: offset, dy: 0))
        case .bottom:
            let shown = CGRect(x: screen.midX - width / 2, y: screen.minY, width: width, height: height)
            return (shown, shown.offsetBy(dx: 0, dy: -height * 1.15))
        }
    }
}
