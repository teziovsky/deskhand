import AppKit
import SwiftUI

/// Shows the onboarding window that matches `AccessibilityOnboarding.phase` and closes the others.
/// Closing a window by hand answers it: the intro means Later, the helper Cancel, all set dismisses.
final class OnboardingWindows: NSObject, NSWindowDelegate {
    private let onboarding: AccessibilityOnboarding
    private let permissions: Permissions
    private var intro: NSWindow?
    private var helper: NSPanel?
    private var allSet: NSWindow?
    private var observation: Task<Void, Never>?
    /// The menu bar icon's frame on screen; the helper opens under it.
    var iconFrame: () -> CGRect? = { nil }

    init(onboarding: AccessibilityOnboarding, permissions: Permissions) {
        self.onboarding = onboarding
        self.permissions = permissions
        super.init()
        observation = Task { [weak self, onboarding] in
            for await phase in Observations({ onboarding.phase }) {
                self?.show(phase)
            }
        }
    }

    /// Where the helper is now (tests).
    var helperWindowFrame: CGRect? { helper?.frame }

    private func show(_ phase: AccessibilityOnboarding.Phase) {
        if phase != .intro { closeIntro() }
        if phase != .allSet { closeAllSet() }
        if phase != .waiting { closeHelper() }
        switch phase {
        case .hidden:
            break
        case .intro where intro == nil:
            intro = present(IntroView(onboarding: onboarding))
        case .waiting where helper == nil:
            showHelper()
        case .allSet where allSet == nil:
            allSet = present(AllSetView(onboarding: onboarding))
        case .intro, .waiting, .allSet:
            break
        }
    }

    private func present(_ view: some View) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = String(localized: "Deskhand", bundle: .module)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        return window
    }

    private func showHelper() {
        let hosting = NSHostingController(rootView: HelperView(onboarding: onboarding, permissions: permissions))
        let panel = NSPanel(contentViewController: hosting)
        panel.styleMask = [.titled, .closable, .utilityWindow, .nonactivatingPanel, .fullSizeContentView]
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        // Size the panel to its content first: placed at 0×0 it would grow later, right and down, off
        // the screen (only a corner was visible at the bottom right).
        let content = hosting.view.fittingSize
        if content.width > 0, content.height > 0 { panel.setContentSize(content) }
        panel.layoutIfNeeded()
        let screens = NSScreen.screens.map(\.visibleFrame)
        let main = NSScreen.main?.visibleFrame ?? screens.first ?? .zero
        panel.setFrame(
            HelperPlacement.belowIcon(helperSize: panel.frame.size, icon: iconFrame(), screens: screens, main: main),
            display: false)
        panel.orderFrontRegardless()
        helper = panel
    }

    // Each window is cleared before it is closed, and not through an `inout` argument: closing calls
    // `windowWillClose` synchronously, which reads these properties (an inout access would still be
    // open then — a Swift exclusivity violation that stopped the app).
    private func closeIntro() {
        let closing = intro
        intro = nil
        closing?.close()
    }

    private func closeAllSet() {
        let closing = allSet
        allSet = nil
        closing?.close()
    }

    private func closeHelper() {
        let closing = helper
        helper = nil
        closing?.close()
    }

    /// If the helper still grows (text wrapping, another language), it is pulled back onto its screen.
    func windowDidResize(_ notification: Notification) {
        guard let helper, notification.object as? NSWindow === helper,
              let screen = (helper.screen ?? NSScreen.main)?.visibleFrame, !screen.contains(helper.frame)
        else { return }
        let frame = helper.frame
        helper.setFrameOrigin(NSPoint(
            x: min(max(frame.minX, screen.minX), screen.maxX - frame.width),
            y: min(max(frame.minY, screen.minY), screen.maxY - frame.height)))
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        // Programmatic closes clear the reference first, so only a user's close gets here with it set.
        if window === intro {
            intro = nil
            onboarding.later()
        } else if window === helper {
            helper = nil
            onboarding.cancel()
        } else if window === allSet {
            allSet = nil
            onboarding.dismissAllSet()
        }
    }
}
