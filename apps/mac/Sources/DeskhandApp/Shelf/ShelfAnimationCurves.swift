import SwiftUI
import DeskhandCore

/// The timings of the `ShelfAnimations` mockup.
enum ShelfAnimationCurves {
    /// Slides in from behind the edge: 520 ms ease-out-quint.
    static let edgeIn = (animation: Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.52), duration: 0.52)
    /// Slides out: 280 ms ease-in.
    static let edgeOut = (animation: Animation.timingCurve(0.55, 0, 1, 0.45, duration: 0.28), duration: 0.28)
    /// The panel growing or shrinking as items come and go.
    static let resize: TimeInterval = 0.2
    /// The floating shelf going from the pointer to its corner with its first file.
    static let toCorner: TimeInterval = 0.35
    /// Opening a stack or going back from it.
    static let stack = Animation.snappy(duration: 0.28)
    /// Items appearing in, or leaving, the grid or list.
    static let items = Animation.snappy(duration: 0.2)
    /// With Reduce motion: a plain fade instead of any movement.
    static let reducedMotionFade: TimeInterval = 0.15

    static func floatingIn(_ animation: FloatingAnimation) -> (Animation, TimeInterval) {
        switch animation {
        case .springPop: (.timingCurve(0.34, 1.56, 0.64, 1, duration: 0.56), 0.56)
        case .fadeRise: (.timingCurve(0.16, 1, 0.3, 1, duration: 0.48), 0.48)
        case .growFromPointer: (.timingCurve(0.34, 1.35, 0.64, 1, duration: 0.5), 0.5)
        }
    }

    static func floatingOut(_ animation: FloatingAnimation) -> (Animation, TimeInterval) {
        switch animation {
        case .springPop, .fadeRise: (.easeIn(duration: 0.22), 0.22)
        case .growFromPointer: (.easeIn(duration: 0.24), 0.24)
        }
    }
}
