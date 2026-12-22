import SwiftUI

/// A thin capsule instead of the system scroller, which is wide whenever macOS shows scroll bars always.
/// It shows while the content scrolls and fades out a moment later.
struct ThinScrollIndicator: ViewModifier {
    let axis: Axis
    @State private var geometry: ScrollGeometry?
    @State private var visible = false
    @State private var hideTask: Task<Void, Never>?

    static let thickness: CGFloat = 4
    static let inset: CGFloat = 3
    static let minimumLength: CGFloat = 24

    func body(content: Content) -> some View {
        content
            .scrollIndicators(.never)
            .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }, action: { old, new in
                geometry = new
                if old.contentOffset != new.contentOffset { flash() }
            })
            .overlay(alignment: axis == .vertical ? .topTrailing : .bottomLeading) { indicator }
    }

    @ViewBuilder private var indicator: some View {
        if let geometry, let thumb = Self.thumb(geometry, axis: axis) {
            Capsule()
                .fill(.secondary)
                .frame(width: axis == .vertical ? Self.thickness : thumb.length,
                       height: axis == .vertical ? thumb.length : Self.thickness)
                .offset(x: axis == .vertical ? -Self.inset : thumb.position,
                        y: axis == .vertical ? thumb.position : -Self.inset)
                .opacity(visible ? 0.8 : 0)
                .animation(.easeOut(duration: 0.2), value: visible)
                .allowsHitTesting(false)
        }
    }

    /// The thumb's length and position along the axis; nil when everything fits.
    static func thumb(_ geometry: ScrollGeometry, axis: Axis) -> (length: CGFloat, position: CGFloat)? {
        let content = axis == .vertical ? geometry.contentSize.height : geometry.contentSize.width
        let container = axis == .vertical ? geometry.containerSize.height : geometry.containerSize.width
        let offset = axis == .vertical ? geometry.contentOffset.y : geometry.contentOffset.x
        return thumb(content: content, container: container, offset: offset)
    }

    static func thumb(content: CGFloat, container: CGFloat, offset: CGFloat) -> (length: CGFloat, position: CGFloat)? {
        guard content > container, container > 0 else { return nil }
        let track = container - 2 * inset
        let length = max(minimumLength, track * container / content)
        let progress = min(max(offset / (content - container), 0), 1)
        return (length, inset + progress * (track - length))
    }

    private func flash() {
        visible = true
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.9))
            guard !Task.isCancelled else { return }
            visible = false
        }
    }
}

extension View {
    func thinScrollIndicator(_ axis: Axis = .vertical) -> some View {
        modifier(ThinScrollIndicator(axis: axis))
    }
}
