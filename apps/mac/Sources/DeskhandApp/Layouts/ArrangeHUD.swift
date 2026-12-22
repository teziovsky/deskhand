import AppKit
import SwiftUI

/// "Arranged Work" at the bottom of the pointer's screen, like the brightness overlay; fades after 2.5 s.
final class ArrangeHUD {
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(title: String, detail: String?) {
        hideTask?.cancel()
        panel?.orderOut(nil)
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        guard let screen else { return }
        let hosting = NSHostingView(rootView: ArrangeHUDView(title: title, detail: detail))
        let size = hosting.fittingSize
        let frame = CGRect(
            x: screen.frame.midX - size.width / 2, y: screen.frame.minY + 140, width: size.width, height: size.height)
        let panel = NSPanel(
            contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isReleasedWhenClosed = false
        panel.contentView = hosting
        panel.orderFrontRegardless()
        self.panel = panel
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard let self, !Task.isCancelled, let panel = self.panel else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.25
                panel.animator().alphaValue = 0
            }, completionHandler: nil)
            try? await Task.sleep(for: .seconds(0.3))
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
            self.panel = nil
        }
    }
}

struct ArrangeHUDView: View {
    let title: String
    let detail: String?

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "rectangle.3.group").font(.system(size: 30))
            Text(title).font(.headline).multilineTextAlignment(.center)
            if let detail {
                Text(detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .padding(20)
        .frame(minWidth: 240, maxWidth: 420)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .padding(20)
    }
}
