import Foundation
import Testing
@testable import DeskhandApp

/// Records what `Permissions` schedules and lets tests fire ticks by hand.
@MainActor
final class FakePollScheduler {
    private(set) var intervals: [TimeInterval] = []
    private(set) var cancelledCount = 0
    private var tick: (@MainActor () -> Void)?
    var isRunning: Bool { tick != nil }

    var scheduler: PollScheduler {
        PollScheduler { [unowned self] interval, tick in
            intervals.append(interval)
            self.tick = tick
            return PollHandle { [unowned self] in
                cancelledCount += 1
                self.tick = nil
            }
        }
    }

    func fire() { tick?() }
}

@MainActor
struct PermissionsTests {
    let poll = FakePollScheduler()

    @Test func pollsEveryTwoSecondsWhileMissing() {
        _ = Permissions(isTrusted: { false }, requestTrust: { false }, scheduler: poll.scheduler)
        #expect(poll.intervals == [2])
    }

    @Test func fastPollingUsesHalfASecond() {
        let permissions = Permissions(isTrusted: { false }, requestTrust: { false }, scheduler: poll.scheduler)
        permissions.fastPolling = true
        #expect(poll.intervals == [2, 0.5])
        #expect(poll.cancelledCount == 1)
        #expect(poll.isRunning)
    }

    @Test func keepsPollingAfterGrantToNoticeRevocation() {
        var trusted = false
        let permissions = Permissions(isTrusted: { trusted }, requestTrust: { false }, scheduler: poll.scheduler)
        trusted = true
        poll.fire()
        #expect(permissions.accessibility)
        #expect(poll.isRunning)
        trusted = false
        poll.fire()
        #expect(!permissions.accessibility)
    }

    @Test func requestUpdatesValueAndNotifies() {
        let permissions = Permissions(isTrusted: { false }, requestTrust: { true }, scheduler: poll.scheduler)
        var updates = 0
        permissions.onUpdate = { updates += 1 }
        permissions.requestAccessibility()
        #expect(permissions.accessibility)
        #expect(updates == 1)
    }
}
