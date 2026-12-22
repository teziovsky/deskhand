import Foundation
import Testing
@testable import DeskhandApp

@MainActor
final class UpdatesModelTests {
    private var events: [String] = []
    private lazy var model = UpdatesModel(hooks: .init(
        setChecksAutomatically: { [unowned self] in events.append("automatic \($0)") },
        check: { [unowned self] in events.append("check") }))

    @Test func aBuildWithoutAFeedDoesNotUpdateItself() {
        let model = UpdatesModel(hooks: nil)
        #expect(!model.isSupported)
        model.checkNow()
        model.setChecksAutomatically(true)
        #expect(!model.checksAutomatically)
    }

    @Test func aFoundVersionStaysOfferedUntilItIsSkippedOrGone() {
        model.found("1.1.0")
        #expect(model.availableVersion == "1.1.0")
        model.chose(.later)
        #expect(model.availableVersion == "1.1.0", "Remind Me Later keeps the menu item")
        model.chose(.skip)
        #expect(model.availableVersion == nil)
        model.found("1.2.0")
        model.upToDate()
        #expect(model.availableVersion == nil)
    }

    @Test func installingKeepsTheOfferInCaseItFails() {
        model.found("1.1.0")
        model.chose(.install)
        #expect(model.availableVersion == "1.1.0")
    }

    @Test func switchAndButtonReachTheUpdater() {
        model.setChecksAutomatically(true)
        model.checkNow()
        #expect(model.checksAutomatically)
        #expect(events == ["automatic true", "check"])
    }

    @Test func theUpdatersOwnStateIsShown() {
        let date = Date(timeIntervalSince1970: 1_000)
        model.refresh(checksAutomatically: true, lastCheck: date)
        #expect(model.checksAutomatically)
        #expect(model.lastCheck == date)
        #expect(events.isEmpty, "showing the state does not set it again")
    }
}
