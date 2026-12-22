import Testing
@testable import DeskhandApp

/// Permission state the tests flip by hand; `Permissions` reads it through its injected checks.
@MainActor
final class FakeTrust {
    var trusted: Bool
    var grantOnRequest = false
    init(trusted: Bool) { self.trusted = trusted }
}

@MainActor
struct AccessibilityOnboardingTests {
    let trust: FakeTrust
    let poll = FakePollScheduler()
    let permissions: Permissions
    let onboarding: AccessibilityOnboarding
    let events: EventLog

    @MainActor final class EventLog { var items: [String] = [] }

    init() {
        self.init(trusted: false)
    }

    init(trusted: Bool) {
        let trust = FakeTrust(trusted: trusted)
        let events = EventLog()
        let permissions = Permissions(
            isTrusted: { trust.trusted },
            requestTrust: {
                if trust.grantOnRequest { trust.trusted = true }
                return trust.trusted
            },
            scheduler: poll.scheduler)
        self.trust = trust
        self.events = events
        self.permissions = permissions
        onboarding = AccessibilityOnboarding(
            permissions: permissions,
            hooks: .init(
                activateApp: { events.items.append("activate") },
                openSettings: { events.items.append("openSettings") }))
        permissions.onUpdate = { [onboarding] in onboarding.permissionChanged() }
    }

    private func grant() {
        trust.trusted = true
        permissions.check()
    }

    @Test func launchWithoutPermissionShowsIntro() {
        onboarding.appLaunched()
        #expect(onboarding.phase == .intro)
        #expect(onboarding.needsAttention)
    }

    @Test func launchWithPermissionStaysHidden() {
        let granted = AccessibilityOnboardingTests(trusted: true)
        granted.onboarding.appLaunched()
        #expect(granted.onboarding.phase == .hidden)
        #expect(!granted.onboarding.needsAttention)
    }

    /// A new user with every module off is not asked for anything.
    @Test func nothingIsAskedUntilAModuleNeedsIt() {
        let onboarding = AccessibilityOnboarding(permissions: permissions, isNeeded: false, hooks: .init())
        onboarding.appLaunched()
        #expect(onboarding.phase == .hidden)
        #expect(!onboarding.needsAttention)
        onboarding.needChanged(true)
        #expect(onboarding.phase == .intro)
        #expect(onboarding.needsAttention)
        onboarding.needChanged(false)
        #expect(onboarding.phase == .hidden)
        #expect(!onboarding.needsAttention)
    }

    /// The need is checked again every 2 s: saying Later must not bring the window straight back.
    @Test func laterIsNotAskedAgainByTheNextCheck() {
        onboarding.appLaunched()
        onboarding.later()
        onboarding.needChanged(true)
        #expect(onboarding.phase == .hidden)
    }

    @Test func laterHidesIntro() {
        onboarding.appLaunched()
        onboarding.later()
        #expect(onboarding.phase == .hidden)
        #expect(onboarding.needsAttention)
    }

    @Test func grantAccessStartsWaitingWithHelperAndFastPolling() {
        onboarding.appLaunched()
        onboarding.grantAccess()
        #expect(onboarding.phase == .waiting)
        #expect(events.items.isEmpty)
        #expect(permissions.fastPolling)
    }

    @Test func grantAccessWhenAlreadyTrustedGoesStraightToAllSet() {
        trust.grantOnRequest = true
        onboarding.appLaunched()
        onboarding.grantAccess()
        #expect(onboarding.phase == .allSet)
        #expect(!permissions.fastPolling)
    }

    @Test func grantedWhileWaitingShowsAllSetAndActivates() {
        onboarding.appLaunched()
        onboarding.grantAccess()
        grant()
        #expect(onboarding.phase == .allSet)
        #expect(events.items == ["activate"])
        #expect(!permissions.fastPolling)
        #expect(!onboarding.needsAttention)
    }

    @Test func cancelClosesHelperAndStopsFastPolling() {
        onboarding.appLaunched()
        onboarding.grantAccess()
        onboarding.cancel()
        #expect(onboarding.phase == .hidden)
        #expect(events.items.isEmpty)
        #expect(!permissions.fastPolling)
    }

    @Test func grantedDuringIntroClosesIntroWithoutAllSet() {
        onboarding.appLaunched()
        grant()
        #expect(onboarding.phase == .hidden)
    }

    @Test func revokedWhileRunningShowsBadgeButNotIntro() {
        let granted = AccessibilityOnboardingTests(trusted: true)
        granted.onboarding.appLaunched()
        granted.trust.trusted = false
        granted.permissions.check()
        #expect(granted.onboarding.phase == .hidden)
        #expect(granted.onboarding.needsAttention)
    }

    @Test func openMouseSettingsHidesAndCallsHook() {
        onboarding.appLaunched()
        onboarding.grantAccess()
        grant()
        onboarding.openSettings()
        #expect(onboarding.phase == .hidden)
        #expect(events.items.last == "openSettings")
    }
}
