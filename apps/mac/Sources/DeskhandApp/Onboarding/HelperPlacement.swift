import AppKit

/// Where the Accessibility helper opens: under the menu bar icon.
nonisolated enum HelperPlacement {
    static let gap: CGFloat = 12
    static let margin: CGFloat = 20

    /// Right under the menu bar icon, centred on it and kept `margin` inside its screen;
    /// the middle of the main screen when the icon's position is unknown.
    static func belowIcon(helperSize size: CGSize, icon: CGRect?, screens: [CGRect], main: CGRect) -> CGRect {
        guard let icon else {
            return CGRect(x: main.midX - size.width / 2, y: main.midY - size.height / 2,
                          width: size.width, height: size.height)
        }
        let screen = screens.first { $0.minX <= icon.midX && icon.midX < $0.maxX } ?? main
        let x = min(max(icon.midX - size.width / 2, screen.minX + margin), screen.maxX - margin - size.width)
        let y = max(min(icon.minY - gap, screen.maxY) - size.height, screen.minY + margin)
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }
}
