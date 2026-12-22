import AppKit
import Testing
@testable import DeskhandApp

@MainActor @Suite struct ServiceFocusReturnTests {
    private final class Clock { var time = Date(timeIntervalSince1970: 0) }

    private let clock = Clock()
    private let finder = NSRunningApplication.current

    private func make(_ given: @escaping (NSRunningApplication) -> Void) -> ServiceFocusReturn {
        ServiceFocusReturn(now: { [clock] in clock.time }, giveBack: given, later: { $0() })
    }

    @Test func activatedBeforeTheCallGivesFocusBack() {
        var given = 0
        let focus = make { _ in given += 1 }
        focus.applicationActivated(finder, isSelf: false)
        focus.applicationActivated(.current, isSelf: true)
        clock.time += 0.2
        focus.serviceHandled()
        #expect(given == 1)
    }

    @Test func activatedAfterTheCallGivesFocusBack() {
        var given = 0
        let focus = make { _ in given += 1 }
        focus.applicationActivated(finder, isSelf: false)
        focus.serviceHandled()
        #expect(given == 0)
        clock.time += 0.3
        focus.applicationActivated(.current, isSelf: true)
        #expect(given == 1)
    }

    @Test func activationLongAfterTheCallKeepsFocus() {
        var given = 0
        let focus = make { _ in given += 1 }
        focus.applicationActivated(finder, isSelf: false)
        focus.serviceHandled()
        clock.time += 5
        focus.applicationActivated(.current, isSelf: true)
        #expect(given == 0)
    }

    @Test func appInUseLongBeforeTheCallIsNotTheService() {
        var given = 0
        let focus = make { _ in given += 1 }
        focus.applicationActivated(finder, isSelf: false)
        focus.applicationActivated(.current, isSelf: true)
        clock.time += 30
        focus.serviceHandled()
        #expect(given == 0)
    }
}
