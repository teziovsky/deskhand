import CoreGraphics

/// Whether a drag in another app should show the shelf.
public enum DragDecision {
    /// The setting decides; a drag from an ignored app never shows it; fn held flips the answer.
    public static func shouldShow(
        settings: ShelfSettings, sourceIgnored: Bool, fnHeld: Bool, pointer: CGPoint, edgeRegion: CGRect?
    ) -> Bool {
        var show = switch settings.appearWhileDragging.valid(for: settings.mode) {
        case .dragStart, .atPointer: true
        case .nearEdge: edgeRegion?.contains(pointer) ?? false
        case .never: false
        }
        if sourceIgnored { show = false }
        return fnHeld ? !show : show
    }

    /// Whether the notch takes drops for this drag: when the shelf would come for it at all.
    /// Where the pointer is does not matter: the notch is its own target.
    public static func notchOffered(settings: ShelfSettings, sourceIgnored: Bool, fnHeld: Bool) -> Bool {
        guard settings.notchDrop else { return false }
        var offered = settings.appearWhileDragging.valid(for: settings.mode) != .never
        if sourceIgnored { offered = false }
        return fnHeld ? !offered : offered
    }

    /// How far from the edge "when the pointer nears the edge" reacts: near it, not only at it
    /// (raised from 2 pt).
    public static let nearEdgeReach: CGFloat = 60

    /// The strip along a screen edge that "when the pointer nears the edge" watches.
    public static func edgeStrip(edge: ShelfEdge, screen: CGRect) -> CGRect {
        let reach = nearEdgeReach
        return switch edge {
        case .right: CGRect(x: screen.maxX - reach, y: screen.minY, width: reach, height: screen.height)
        case .left: CGRect(x: screen.minX, y: screen.minY, width: reach, height: screen.height)
        case .bottom: CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: reach)
        }
    }
}
