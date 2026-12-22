import AppKit
import SwiftUI

/// "Keep this display mode?" centred on the display that changed, while the revert countdown runs.
final class ModeConfirmWindow {
    private let switcher: ModeSwitcher
    private var panel: NSPanel?
    private var observation: Task<Void, Never>?

    init(switcher: ModeSwitcher) {
        self.switcher = switcher
        observation = Task { [weak self, switcher] in
            for await countdown in Observations({ switcher.countdown }) {
                self?.update(countdown)
            }
        }
    }

    private func update(_ countdown: ModeSwitcher.Countdown?) {
        guard let countdown else {
            panel?.orderOut(nil)
            panel = nil
            return
        }
        guard panel == nil else { return }
        let hosting = NSHostingView(rootView: ModeConfirmView(switcher: switcher))
        let size = hosting.fittingSize
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
                == countdown.display
        } ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? .zero
        let frame = CGRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                           width: size.width, height: size.height)
        let panel = KeyPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
                             defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .modalPanel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.contentView = hosting
        panel.orderFrontRegardless()
        panel.makeKey()
        self.panel = panel
    }
}

/// Takes ↩ (Keep) and Esc (Revert) without activating the app.
private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

struct ModeConfirmView: View {
    let switcher: ModeSwitcher

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Keep this display mode?", bundle: .module).font(.headline)
            if let countdown = switcher.countdown {
                Text("""
                    \(countdown.displayName) switched to a new mode. It goes back in \(countdown.secondsLeft) s \
                    unless you keep it.
                    """, bundle: .module)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button(action: switcher.revert) { Text("Revert", bundle: .module) }
                    .keyboardShortcut(.cancelAction)
                Button(action: switcher.keep) { Text("Keep", bundle: .module) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(20)
        .frame(width: 380)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .padding(20)
        .environment(\.controlActiveState, .key)
    }
}
