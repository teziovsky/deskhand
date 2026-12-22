import AppKit

/// Where a click or drag lands on a capsule, as a 0…1 value.
enum CapsuleMath {
    static func value(at x: CGFloat, width: CGFloat) -> Double {
        guard width > 0 else { return 0 }
        return min(max(Double(x / width), 0), 1)
    }
}

/// A full-width capsule slider for the menu (mockup `MenuV2`, like Control Center): the fill shows the value,
/// a symbol sits on the left and the percentage on the right, inside the capsule.
/// An AppKit view rather than SwiftUI so clicks and drags arrive reliably while the menu tracks the mouse.
final class MenuCapsuleSlider: NSView {
    static let capsuleHeight: CGFloat = 22
    /// Space around the capsule inside the menu row.
    static let insets = NSEdgeInsets(top: 3, left: MenuMetrics.contentInset, bottom: 4, right: MenuMetrics.contentInset)

    var value: Double {
        didSet { needsDisplay = true }
    }

    var isEnabled: Bool {
        didSet { needsDisplay = true }
    }

    private let symbol: String
    private let tint: NSColor?
    private let onChange: (Double) -> Void

    init(value: Double, symbol: String, tint: NSColor?, isEnabled: Bool, onChange: @escaping (Double) -> Void) {
        self.value = value
        self.symbol = symbol
        self.tint = tint
        self.isEnabled = isEnabled
        self.onChange = onChange
        super.init(frame: NSRect(
            x: 0, y: 0, width: MenuMetrics.width,
            height: Self.capsuleHeight + Self.insets.top + Self.insets.bottom))
        autoresizingMask = .width
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The capsule's rectangle inside the view.
    var capsuleRect: NSRect {
        NSRect(
            x: Self.insets.left, y: Self.insets.bottom,
            width: max(bounds.width - Self.insets.left - Self.insets.right, 0), height: Self.capsuleHeight)
    }

    /// Sets the value from a point's x in view coordinates (clicks, drags and tests).
    func track(x: CGFloat) {
        guard isEnabled else { return }
        let rect = capsuleRect
        value = CapsuleMath.value(at: x - rect.minX, width: rect.width)
        onChange(value)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Tracks the drag in its own loop, like NSSlider: the menu never sees the drag or the mouse-up, so letting go
    /// outside the menu doesn't close it.
    override func mouseDown(with event: NSEvent) {
        track(x: convert(event.locationInWindow, from: nil).x)
        guard let window else { return }
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            track(x: convert(next.locationInWindow, from: nil).x)
            if next.type == .leftMouseUp { break }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = capsuleRect
        let radius = rect.height / 2
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let alpha: CGFloat = isEnabled ? 1 : 0.45

        // Track.
        NSColor.labelColor.withAlphaComponent(dark ? 0.14 : 0.1).setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()

        // Fill: at least a circle wide so the low end still reads as a knob.
        let fillWidth = max(rect.height, rect.width * value)
        let fillRect = NSRect(x: rect.minX, y: rect.minY, width: min(fillWidth, rect.width), height: rect.height)
        let fillColor = tint ?? (dark ? NSColor(white: 0.93, alpha: 1) : .white)
        fillColor.withAlphaComponent(alpha).setFill()
        let fill = NSBezierPath(roundedRect: fillRect, xRadius: radius, yRadius: radius)
        fill.fill()
        if tint == nil, !dark {
            NSColor.black.withAlphaComponent(0.08).setStroke()
            fill.lineWidth = 0.5
            fill.stroke()
        }

        // Symbol on the fill, darker than it.
        let onFill = tint == nil ? NSColor(white: dark ? 0.28 : 0.38, alpha: alpha)
            : NSColor(red: 0.36, green: 0.22, blue: 0.05, alpha: alpha)
        let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
            .applying(.init(paletteColors: [onFill]))
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) {
            let size = image.size
            image.draw(in: NSRect(
                x: rect.minX + 8, y: rect.midY - size.height / 2, width: size.width, height: size.height))
        }

        // Percentage on the right: on the fill when it reaches that far.
        let text = value.formatted(.percent.precision(.fractionLength(0)))
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        let textSize = (text as NSString).size(withAttributes: [.font: font])
        let textX = rect.maxX - 10 - textSize.width
        let covered = fillRect.maxX > textX
        let textColor = covered ? onFill : NSColor.secondaryLabelColor.withAlphaComponent(alpha)
        (text as NSString).draw(
            at: NSPoint(x: textX, y: rect.midY - textSize.height / 2),
            withAttributes: [.font: font, .foregroundColor: textColor])
    }
}

/// Shared measurements of the menu's own rows.
enum MenuMetrics {
    /// The menu's width (mockup `MenuV2`); native items and custom rows share it.
    static let width: CGFloat = 320
    /// Left and right inset of custom content, in line with the native items' highlight.
    static let contentInset: CGFloat = 9
}
