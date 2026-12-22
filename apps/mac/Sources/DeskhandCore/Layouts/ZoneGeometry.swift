import CoreGraphics
import Foundation

/// Zones to frames and back. Frames here are AppKit (origin bottom-left of the main display).
public enum ZoneGeometry {
    /// The frame for `zone` in a display's visible area; nil for `.keep`.
    public static func frame(zone: Zone, in visible: CGRect) -> CGRect? {
        switch zone {
        case .keep: return nil
        case .full: return visible
        case .left:
            let half = (visible.width / 2).rounded()
            return CGRect(x: visible.minX, y: visible.minY, width: half, height: visible.height)
        case .right:
            let half = (visible.width / 2).rounded()
            return CGRect(x: visible.maxX - half, y: visible.minY, width: half, height: visible.height)
        case let .frame(x, y, width, height):
            let size = CGSize(width: (visible.width * width).rounded(), height: (visible.height * height).rounded())
            let left = (visible.minX + visible.width * x).rounded()
            let top = visible.maxY - (visible.height * y).rounded()
            return CGRect(x: left, y: top - size.height, width: size.width, height: size.height)
        }
    }

    /// The zone a window at `frame` is in. With `snap`, nearly full or half frames round to `.full` / halves.
    public static func zone(for frame: CGRect, in visible: CGRect, snap: Bool) -> Zone {
        guard visible.width > 0, visible.height > 0 else { return .keep }
        if snap {
            let covered = frame.intersection(visible)
            let coverage = covered.isNull ? 0 : covered.width * covered.height / (visible.width * visible.height)
            if coverage >= 0.9 { return .full }
            let widthShare = frame.width / visible.width
            let heightShare = min(frame.height, visible.height) / visible.height
            let edge = visible.width * 0.05
            if (0.45...0.55).contains(widthShare), heightShare >= 0.9 {
                if abs(frame.minX - visible.minX) <= edge { return .left }
                if abs(frame.maxX - visible.maxX) <= edge { return .right }
            }
        }
        func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }
        let x = clamp((frame.minX - visible.minX) / visible.width)
        let y = clamp((visible.maxY - frame.maxY) / visible.height)
        return .frame(
            x: x, y: y, width: min(clamp(frame.width / visible.width), 1 - x),
            height: min(clamp(frame.height / visible.height), 1 - y))
    }

    /// AppKit rect → Accessibility rect (origin top-left of the main display, y grows down).
    public static func axRect(fromAppKit rect: CGRect, mainHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: mainHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public static func appKitRect(fromAX rect: CGRect, mainHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: mainHeight - rect.maxY, width: rect.width, height: rect.height)
    }
}
