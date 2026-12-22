import AppKit

/// The app icon's glyph, drawn for the menu bar: a screen split into places for windows, with the pointer in the
/// last one. 18 pt like the other menu bar icons, 16 pt of it filled (a smaller one looked lost);
/// tile edges sit on half points, so they stay sharp at 2x. Template, so it follows the bar's look.
enum MenuBarGlyph {
    /// Where the attention dot goes, from the glyph's top-left corner: the middle of the top-right tile.
    static let attentionDotCenter = CGPoint(x: 13, y: 4.25)
    static let attentionDotSize: CGFloat = 6

    /// With `attention` the top-right tile is left out: the orange dot (a separate view) takes its place.
    static func image(attention: Bool = false) -> NSImage {
        let glyph = path(attention: attention)
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(.black)
            context.addPath(glyph)
            context.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = String(localized: "Deskhand", bundle: .module)
        return image
    }

    private static func path(attention: Bool) -> CGPath {
        let pointer = pointer()
        let tiles = CGMutablePath()
        // Corners on the outline of the "screen" are large, the inner ones small.
        tiles.addPath(tile(CGRect(x: 1, y: 1, width: 6.5, height: 6.5), topLeft: 3.25))
        if !attention { tiles.addPath(tile(CGRect(x: 9, y: 1, width: 8, height: 6.5), topRight: 3.25)) }
        tiles.addPath(tile(CGRect(x: 1, y: 9, width: 6.5, height: 8), bottomLeft: 3.25))
        let glyph = CGMutablePath()
        glyph.addPath(tiles.subtracting(grown(pointer, by: 1.35)))
        glyph.addPath(pointer)
        return glyph
    }

    private static func pointer() -> CGPath {
        let arrow = CGMutablePath()
        arrow.addLines(between: [
            CGPoint(x: 8.35, y: 8.35), CGPoint(x: 11.37, y: 16.75), CGPoint(x: 13.05, y: 13.05),
            CGPoint(x: 16.75, y: 11.37)
        ])
        arrow.closeSubpath()
        return grown(arrow, by: 0.6)  // rounds the corners
    }

    /// The shape with an even, round-cornered margin added around it.
    private static func grown(_ path: CGPath, by margin: CGFloat) -> CGPath {
        path.union(path.copy(strokingWithWidth: margin * 2, lineCap: .round, lineJoin: .round, miterLimit: 1))
    }

    private static func tile(
        _ rect: CGRect, topLeft: CGFloat = 1, topRight: CGFloat = 1, bottomLeft: CGFloat = 1
    ) -> CGPath {
        let path = CGMutablePath()
        let corners = [
            (CGPoint(x: rect.maxX, y: rect.minY), topRight), (CGPoint(x: rect.maxX, y: rect.maxY), 1),
            (CGPoint(x: rect.minX, y: rect.maxY), bottomLeft), (CGPoint(x: rect.minX, y: rect.minY), topLeft)
        ]
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        for (index, (corner, radius)) in corners.enumerated() {
            path.addArc(tangent1End: corner, tangent2End: corners[(index + 1) % 4].0, radius: radius)
        }
        path.closeSubpath()
        return path
    }
}
