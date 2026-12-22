import AppKit
import SwiftUI

/// The brightness overlay (mockup `BrightnessHUD`): a glass panel at the bottom of each display that
/// changed, fading out after 1.2 s.
final class BrightnessHUD {
    private var panels: [NSPanel] = []
    private var hideTask: Task<Void, Never>?

    func show(title: String, value: Double, count: Int, on frames: [CGRect]) {
        hideTask?.cancel()
        panels.forEach { $0.orderOut(nil) }
        panels = frames.map { makePanel(title: title, value: value, count: count, screen: $0) }
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard let self, !Task.isCancelled else { return }
            let fading = panels
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.25
                fading.forEach { $0.animator().alphaValue = 0 }
            }, completionHandler: nil)
            try? await Task.sleep(for: .seconds(0.3))
            guard !Task.isCancelled else { return }
            panels.forEach { $0.orderOut(nil) }
            panels = []
        }
    }

    private func makePanel(title: String, value: Double, count: Int, screen: CGRect) -> NSPanel {
        let hosting = NSHostingView(rootView: BrightnessHUDView(title: title, value: value, count: count))
        let size = hosting.fittingSize
        let frame = CGRect(x: screen.midX - size.width / 2, y: screen.minY + 140, width: size.width,
                           height: size.height)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
                            defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isReleasedWhenClosed = false
        panel.contentView = hosting
        panel.orderFrontRegardless()
        return panel
    }
}

struct BrightnessHUDView: View {
    let title: String
    let value: Double
    let count: Int

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "sun.max.fill").font(.system(size: 40))
            Text(title).font(.headline)
            ProgressView(value: value).progressViewStyle(.linear)
            Text(count > 1
                 ? String(localized: "\(Int((value * 100).rounded()))% · \(count) displays", bundle: .module)
                 : (value).formatted(.percent.precision(.fractionLength(0))))
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(20)
        .frame(width: 240)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .padding(20)
    }
}
