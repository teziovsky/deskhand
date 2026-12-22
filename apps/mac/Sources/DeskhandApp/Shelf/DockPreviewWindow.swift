import AppKit
import SwiftUI
import DeskhandCore

/// While the floating shelf is dragged against a screen edge: the edge glows and a dashed outline shows
/// where the docked shelf will be (mockup `shelf-docking`). It takes no clicks.
final class DockPreviewWindow {
    private var panel: NSPanel?

    func show(edge: ShelfEdge, outline: CGRect, screen: CGRect) {
        let panel = self.panel ?? makePanel()
        panel.setFrame(screen, display: false)
        let local = outline.offsetBy(dx: -screen.minX, dy: -screen.minY)
        panel.contentView = NSHostingView(rootView: DockPreviewView(
            edge: edge, outline: CGRect(x: local.minX, y: screen.height - local.maxY,
                                        width: local.width, height: local.height)))
        panel.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        self.panel = panel
        return panel
    }
}

private struct DockPreviewView: View {
    let edge: ShelfEdge
    /// In the view's top-left coordinates.
    let outline: CGRect

    var body: some View {
        ZStack(alignment: alignment) {
            Color.clear
            // The glowing edge.
            Rectangle()
                .fill(Color.accentColor)
                .frame(width: edge == .bottom ? nil : 4, height: edge == .bottom ? 4 : nil)
                .shadow(color: .accentColor, radius: 12)
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .background(Color.accentColor.opacity(0.12), in: .rect(cornerRadius: 22, style: .continuous))
                .frame(width: outline.width, height: outline.height)
                .position(x: outline.midX, y: outline.midY)
            Text("Release to dock here", bundle: .module)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.accentColor, in: .capsule)
                .position(x: hint.x, y: hint.y)
        }
        .ignoresSafeArea()
    }

    private var alignment: Alignment {
        switch edge {
        case .left: .leading
        case .right: .trailing
        case .bottom: .bottom
        }
    }

    /// Beside the outline, on the screen's side.
    private var hint: CGPoint {
        switch edge {
        case .left: CGPoint(x: outline.maxX + 110, y: outline.midY)
        case .right: CGPoint(x: outline.minX - 110, y: outline.midY)
        case .bottom: CGPoint(x: outline.midX, y: outline.minY - 22)
        }
    }
}
