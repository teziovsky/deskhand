import CoreGraphics

/// Where the built-in display's notch is (AppKit screen coordinates).
public enum NotchGeometry {
    /// The notch is the gap between the screen's two top auxiliary areas, up to the top of the screen.
    public static func notch(screen: CGRect, leftArea: CGRect?, rightArea: CGRect?) -> CGRect? {
        guard let leftArea, let rightArea, rightArea.minX > leftArea.maxX else { return nil }
        let bottom = min(leftArea.minY, rightArea.minY)
        return CGRect(x: leftArea.maxX, y: bottom, width: rightArea.minX - leftArea.maxX, height: screen.maxY - bottom)
    }

    /// The drop window: the notch with room around and below it. The notch is a hole in the display, so
    /// what lights up must lie outside it: the part that grows below it (with the tray) and the glow.
    public static func windowFrame(notch: CGRect) -> CGRect {
        CGRect(x: notch.minX - 40, y: notch.minY - 56, width: notch.width + 80, height: notch.height + 56)
    }
}
