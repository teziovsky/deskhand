import AppKit
import Testing
@testable import DeskhandApp

@MainActor @Suite struct OnboardingWindowsTests {
    /// Grant Accessibility… from the intro: the intro window closes while the helper opens. Closing used to
    /// go through an `inout` property that `windowWillClose` read again — a Swift exclusivity violation
    /// that stopped the app (2026-11-29). If it comes back, this test traps.
    @Test func grantFromTheIntroOpensTheHelper() async throws {
        _ = NSApplication.shared
        let trust = FakeTrust(trusted: false)
        let poll = FakePollScheduler()
        let permissions = Permissions(isTrusted: { trust.trusted }, requestTrust: { false }, scheduler: poll.scheduler)
        let onboarding = AccessibilityOnboarding(
            permissions: permissions, hooks: .init(activateApp: {}, openSettings: {}))
        let windows = OnboardingWindows(onboarding: onboarding, permissions: permissions)
        onboarding.appLaunched()
        try await Task.sleep(for: .milliseconds(200))
        #expect(onboarding.phase == .intro)
        onboarding.grantAccess()
        try await Task.sleep(for: .milliseconds(200))
        #expect(onboarding.phase == .waiting)
        // Placed with its real size, fully on a screen (it was placed at 0×0 and then grew off screen).
        let frame = try #require(windows.helperWindowFrame)
        #expect(frame.width >= 300)
        #expect(frame.height >= 150)
        #expect(NSScreen.screens.contains { $0.visibleFrame.contains(frame) })
        onboarding.cancel()
        try await Task.sleep(for: .milliseconds(200))
        _ = windows
    }
}
