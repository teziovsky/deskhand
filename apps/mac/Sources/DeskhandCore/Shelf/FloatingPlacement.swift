import CoreGraphics

/// Where the floating shelf goes. Frames are in AppKit screen coordinates (origin bottom-left).
public enum FloatingPlacement {
    /// Identifies a display arrangement, so each one remembers its own panel position.
    public static func arrangementKey(_ screens: [CGRect]) -> String {
        screens
            .map { "\(Int($0.minX)),\(Int($0.minY)),\(Int($0.width)),\(Int($0.height))" }
            .sorted()
            .joined(separator: "|")
    }

    /// Keeps a frame that is fully on one screen; pulls one that sticks out fully onto the screen it
    /// overlaps most; puts one that is on no screen at the main screen's default spot.
    public static func clamp(_ frame: CGRect, to visibleFrames: [CGRect], main: CGRect) -> CGRect {
        let area = frame.width * frame.height
        let overlaps = visibleFrames.map { screen -> (CGRect, CGFloat) in
            let common = screen.intersection(frame)
            return (screen, common.isNull ? 0 : common.width * common.height)
        }
        guard let (screen, overlap) = overlaps.max(by: { $0.1 < $1.1 }), overlap > 0, area > 0 else {
            return defaultFrame(size: frame.size, main: main)
        }
        if screen.contains(frame) { return frame }
        var moved = frame
        moved.origin.x = max(min(max(frame.minX, screen.minX), screen.maxX - frame.width), screen.minX)
        // Taller than the screen: keep the top (with the drag handle) visible.
        moved.origin.y = min(max(frame.minY, screen.minY), screen.maxY - frame.height)
        return moved
    }

    /// In a corner of `screen`'s visible area, 20 pt in (where a shelf with files goes).
    /// `.lastPosition` has no corner; it is treated as top right.
    public static func cornerFrame(size: CGSize, position: FloatingPosition, screen: CGRect) -> CGRect {
        let left = screen.minX + 20, right = screen.maxX - 20 - size.width
        let bottom = screen.minY + 20, top = screen.maxY - 20 - size.height
        let (x, y): (CGFloat, CGFloat) = switch position {
        case .topRight, .lastPosition: (right, top)
        case .topLeft: (left, top)
        case .bottomRight: (right, bottom)
        case .bottomLeft: (left, bottom)
        }
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    /// Next to the pointer: the glass's top-left 24 pt right of and below it, kept on the pointer's screen.
    /// The frame has a 20 pt transparent margin around the glass.
    public static func nearPointer(_ point: CGPoint, size: CGSize, screens: [CGRect], main: CGRect) -> CGRect {
        let frame = CGRect(x: point.x + 24 - 20, y: point.y - 24 + 20 - size.height,
                           width: size.width, height: size.height)
        let screen = screens.first { $0.insetBy(dx: -1, dy: -1).contains(point) } ?? main
        return clamp(frame, to: [screen], main: main)
    }

    /// The same place on another screen, measured from the visible area's top-left, kept on it.
    public static func moved(_ frame: CGRect, from source: CGRect, to target: CGRect) -> CGRect {
        let moved = CGRect(x: target.minX + (frame.minX - source.minX),
                           y: target.maxY - (source.maxY - frame.maxY) - frame.height,
                           width: frame.width, height: frame.height)
        return clamp(moved, to: [target], main: target)
    }

    /// Top-right of the main screen's visible area, 20 pt in.
    public static func defaultFrame(size: CGSize, main: CGRect) -> CGRect {
        CGRect(x: main.maxX - 20 - size.width, y: main.maxY - 20 - size.height, width: size.width, height: size.height)
    }
}
