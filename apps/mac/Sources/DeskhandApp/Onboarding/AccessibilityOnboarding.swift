import AppKit

/// Guides the user through granting Accessibility: an intro on launch, a helper next to System Settings
/// while waiting, and "You're all set" once granted. Call `permissionChanged()` from `Permissions.onUpdate`.
@Observable
final class AccessibilityOnboarding {
    enum Phase: Equatable {
        /// No onboarding window is shown.
        case hidden
        /// "Allow Accessibility" with Later / Grant Access….
        case intro
        /// The helper is shown next to System Settings; the permission is polled fast.
        case waiting
        /// "You're all set".
        case allSet
    }

    /// App side effects; faked in tests. The windows follow `phase` on their own.
    struct Hooks {
        var activateApp: () -> Void = { NSApp.activate() }
        var openSettings: () -> Void = {}
    }

    private(set) var phase: Phase = .hidden

    /// A module that is on needs Accessibility; without one the app never asks for it.
    private(set) var isNeeded: Bool

    /// True while Accessibility is needed and missing: the menu bar dot and the Grant Accessibility… menu item.
    var needsAttention: Bool { isNeeded && !permissions.accessibility }

    @ObservationIgnored private let permissions: Permissions
    @ObservationIgnored private let hooks: Hooks

    init(permissions: Permissions, isNeeded: Bool = true, hooks: Hooks) {
        self.permissions = permissions
        self.isNeeded = isNeeded
        self.hooks = hooks
    }

    func appLaunched() {
        phase = needsAttention ? .intro : .hidden
    }

    /// A module was switched: the first one that needs Accessibility asks for it.
    func needChanged(_ needed: Bool) {
        guard needed != isNeeded else { return }
        isNeeded = needed
        if needsAttention, phase == .hidden { phase = .intro }
        if !needed, phase == .intro { phase = .hidden }
    }

    func later() {
        if phase == .intro { phase = .hidden }
    }

    /// From the intro, the menu item or the General page. The system alert this shows has its own
    /// "Open System Settings" button, so System Settings is not opened here.
    func grantAccess() {
        guard phase != .waiting else { return }
        permissions.requestAccessibility()
        if permissions.accessibility {
            phase = .allSet
            return
        }
        permissions.fastPolling = true
        phase = .waiting
    }

    func cancel() {
        guard phase == .waiting else { return }
        permissions.fastPolling = false
        phase = .hidden
    }

    func permissionChanged() {
        guard permissions.accessibility else { return }
        switch phase {
        case .waiting:
            permissions.fastPolling = false
            hooks.activateApp()
            phase = .allSet
        case .intro:
            phase = .hidden
        case .hidden, .allSet:
            break
        }
    }

    func openSettings() {
        phase = .hidden
        hooks.openSettings()
    }

    func dismissAllSet() {
        if phase == .allSet { phase = .hidden }
    }
}
