import AppKit
import Testing
@testable import DeskhandApp

@MainActor @Suite final class ForegroundPresenceTests {
    private var policies: [NSApplication.ActivationPolicy] = []
    private var activations = 0

    private func make() -> ForegroundPresence {
        ForegroundPresence(
            setPolicy: { [unowned self] in policies.append($0) },
            activate: { [unowned self] in activations += 1 })
    }

    /// An accessory app cannot bring its window above a full-screen app: it becomes a regular app first.
    @Test func openingMakesTheAppRegularAndActivatesIt() {
        let presence = make()
        presence.windowOpened()
        #expect(policies == [.regular])
        #expect(activations == 1)
    }

    @Test func showingAgainOnlyActivates() {
        let presence = make()
        presence.windowOpened()
        presence.windowOpened()
        #expect(policies == [.regular])
        #expect(activations == 2)
    }

    @Test func closingGoesBackToMenuBarOnly() {
        let presence = make()
        presence.windowOpened()
        presence.windowClosed()
        #expect(policies == [.regular, .accessory])
        presence.windowClosed()
        #expect(policies == [.regular, .accessory])
    }
}
