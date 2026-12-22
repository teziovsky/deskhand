import AppKit
import Observation
import SwiftUI
import DeskhandCore

/// Lets a drag end on the notch: while something is dragged, a window shaped like the notch sits on
/// it (black, so it cannot be seen there) and lights up when the drag hovers it.
final class NotchDropTarget {
    private let onDrop: (NSPasteboard) -> Bool
    private var panels: [NSPanel] = []
    private var states: [NotchDropState] = []
    private var hideTask: Task<Void, Never>?
    /// Lit (a thin ring around the notch) while the shelf would come for this drag.
    private var ready = false

    init(onDrop: @escaping (NSPasteboard) -> Bool) {
        self.onDrop = onDrop
    }

    func dragStarted() {
        hideTask?.cancel()
        guard panels.isEmpty else { return }
        for screen in NSScreen.screens {
            guard let notch = NotchGeometry.notch(
                screen: screen.frame, leftArea: screen.auxiliaryTopLeftArea, rightArea: screen.auxiliaryTopRightArea)
            else { continue }
            panels.append(makePanel(notch: notch))
        }
        states.forEach { $0.ready = ready }
    }

    /// Follows Appear while dragging: lit as the shelf would be.
    func setReady(_ ready: Bool) {
        guard ready != self.ready else { return }
        self.ready = ready
        states.forEach { $0.ready = ready }
    }

    /// Shows or takes away the notch target mid-drag (fn pressed or released).
    func setOffered(_ offered: Bool) {
        if offered {
            dragStarted()
        } else if !panels.isEmpty {
            hideTask?.cancel()
            panels.forEach { $0.orderOut(nil) }
            panels = []
            states = []
        }
    }

    /// Stays a moment after the drag, so a drop on the notch can land.
    func dragEnded() {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled else { return }
            panels.forEach { $0.orderOut(nil) }
            panels = []
            states = []
            ready = false
        }
    }

    private func makePanel(notch: CGRect) -> NSPanel {
        let frame = NotchGeometry.windowFrame(notch: notch)
        let panel = NSPanel(
            contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        let local = notch.offsetBy(dx: -frame.minX, dy: -frame.minY)
        let view = NotchDropView(notch: local, onDrop: onDrop)
        states.append(view.state)
        panel.contentView = view
        panel.orderFrontRegardless()
        return panel
    }
}

@Observable final class NotchDropState {
    /// The shelf would come for this drag: a thin lit ring around the notch.
    var ready = false
    /// The drag is over the notch: it grows below the notch with the tray.
    var targeted = false
}

/// Draws the notch shape and accepts drops on it; transparent elsewhere, so the rest passes through.
final class NotchDropView: NSView {
    private let onDrop: (NSPasteboard) -> Bool
    let state = NotchDropState()
    /// The notch and the glow below and beside it (view coordinates); drops elsewhere pass by.
    private let target: CGRect

    init(notch: CGRect, onDrop: @escaping (NSPasteboard) -> Bool) {
        self.onDrop = onDrop
        target = CGRect(x: notch.minX - NotchGlow.targetedGrowth.width / 2,
            y: notch.minY - NotchGlow.targetedGrowth.height,
                        width: notch.width + NotchGlow.targetedGrowth.width,
                        height: notch.height + NotchGlow.targetedGrowth.height)
        super.init(frame: .zero)
        registerForDraggedTypes(ShelfDropContainer.acceptedTypes)
        let glow = NSHostingView(rootView: NotchGlow(state: state, notchSize: notch.size))
        glow.autoresizingMask = [.width, .height]
        addSubview(glow)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() {
        super.layout()
        subviews.forEach { $0.frame = bounds }
    }

    func accept(_ pasteboard: NSPasteboard) -> Bool {
        onDrop(pasteboard)
    }

    func isOverNotch(_ point: CGPoint) -> Bool {
        target.contains(point)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        update(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        update(sender)
    }

    /// Only drags from other apps, and only over the notch itself.
    private func update(_ sender: NSDraggingInfo) -> NSDragOperation {
        let over = sender.draggingSource == nil && isOverNotch(convert(sender.draggingLocation, from: nil))
        if state.targeted != over { state.targeted = over }
        return over ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        state.targeted = false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let over = sender.draggingSource == nil && isOverNotch(convert(sender.draggingLocation, from: nil))
        state.targeted = false
        return over && accept(sender.draggingPasteboard)
    }
}

/// The notch is a hole in the display: nothing inside it shows. So everything lit lies outside it —
/// ready: a thin ring just around it; targeted: a part growing below it with the tray.
struct NotchGlow: View {
    static let readyGrowth = CGSize(width: 8, height: 5)
    static let targetedGrowth = CGSize(width: 24, height: 30)

    let state: NotchDropState
    let notchSize: CGSize

    var body: some View {
        let targeted = state.targeted
        let lit = targeted || state.ready
        let growth = targeted ? Self.targetedGrowth : lit ? Self.readyGrowth : .zero
        let radius: CGFloat = targeted ? 16 : 10
        VStack(spacing: 0) {
            UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius, style: .continuous)
                .fill(.black)
                // Sides and bottom only: the top meets the bezel, a line there would show.
                .overlay {
                    NotchOutline(radius: radius)
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .opacity(lit ? 1 : 0)
                }
                .overlay(alignment: .bottom) {
                    // In the part below the notch, so it is not hidden behind it.
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.bottom, 7)
                        .opacity(targeted ? 1 : 0)
                }
                .shadow(color: Color.accentColor.opacity(targeted ? 0.85 : lit ? 0.5 : 0), radius: targeted ? 12 : 7)
                .frame(width: notchSize.width + growth.width, height: notchSize.height + growth.height)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(duration: 0.3, bounce: 0.3), value: targeted)
        .animation(.easeOut(duration: 0.2), value: lit)
    }
}

/// The notch's sides and bottom with rounded lower corners, open at the top.
nonisolated struct NotchOutline: Shape {
    var radius: CGFloat

    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let radius = min(radius, rect.width / 2, rect.height)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - radius))
        path.addArc(center: CGPoint(x: rect.minX + radius, y: rect.maxY - radius), radius: radius,
                    startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.maxY))
        path.addArc(center: CGPoint(x: rect.maxX - radius, y: rect.maxY - radius), radius: radius,
                    startAngle: .degrees(90), endAngle: .degrees(0), clockwise: true)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
