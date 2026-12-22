import AppKit

/// A menu row with a switch (this app uses switches, never checkboxes). The whole row toggles the switch and keeps the
/// menu open; it highlights on hover like a native item.
final class MenuSwitchRowView: NSView {
    static let height: CGFloat = 24

    var isOn: Bool { toggle.state == .on }

    private let icon = NSImageView()
    private let label: NSTextField
    private let toggle = NSSwitch()
    private let onChange: (Bool) -> Void
    private var hovered = false {
        didSet { if hovered != oldValue { updateColors() } }
    }

    init(title: String, symbol: String, isOn: Bool, onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        label = NSTextField(labelWithString: title)
        super.init(frame: NSRect(x: 0, y: 0, width: MenuMetrics.width, height: Self.height))
        autoresizingMask = .width

        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 13, weight: .regular)
        label.font = .menuFont(ofSize: 0)
        toggle.controlSize = .mini
        toggle.state = isOn ? .on : .off
        toggle.target = self
        toggle.action = #selector(switchFlipped)

        for view in [icon, label, toggle] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: MenuRowStyle.textInset),
            icon.widthAnchor.constraint(equalToConstant: MenuRowStyle.iconWidth),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            toggle.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -MenuRowStyle.textInset),
            toggle.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: toggle.leadingAnchor, constant: -8)
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(title)
        updateColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Flips the switch as a click on the row does (also tests). A click on the switch itself, so the knob slides
    /// instead of jumping; the switch's action reports the change.
    func flip() {
        toggle.performClick(nil)
    }

    @objc private func switchFlipped() {
        onChange(isOn)
    }

    // MARK: Click anywhere on the row

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { flip() }
    }

    override func accessibilityPerformPress() -> Bool {
        flip()
        return true
    }

    override func accessibilityValue() -> Any? { isOn }

    // MARK: Hover highlight

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // A menu reopened under a still pointer doesn't send mouseExited for the old session.
        hovered = false
    }

    private var highlighted: Bool { hovered || enclosingMenuItem?.isHighlighted == true }

    private func updateColors() {
        let color: NSColor = highlighted ? .selectedMenuItemTextColor : .labelColor
        label.textColor = color
        icon.contentTintColor = color
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard highlighted else { return }
        NSColor.controlAccentColor.setFill()
        let rect = bounds.insetBy(dx: MenuRowStyle.cardInset, dy: 0)
        NSBezierPath(roundedRect: rect, xRadius: MenuRowStyle.highlightRadius, yRadius: MenuRowStyle.highlightRadius)
            .fill()
    }
}
