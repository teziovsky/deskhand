import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class AeroSpaceSourceTests {
    private var runs = 0
    private var result: (Int32, String) = (0, "")

    private func make() -> AeroSpaceSource {
        AeroSpaceSource(run: { [unowned self] _ in
            runs += 1
            return result
        })
    }

    @Test func parsesAeroSpaceLines() {
        let output = """
            21166\tR1\ttrue\tcom.apple.finder\tFinder\tDownloads

            21060\tR2\tfalse\tcom.mitchellh.ghostty\tGhostty\tclaude\twith a tab
            junk line
            """
        let windows = AeroSpaceSource.parse(output)
        #expect(windows.count == 2)
        #expect(windows[0].id == 21166)
        #expect(windows[0].desktop == "R1")
        #expect(windows[0].desktopVisible)
        #expect(windows[0].bundleID == "com.apple.finder")
        #expect(windows[0].appName == "Finder")
        #expect(windows[0].title == "Downloads")
        #expect(!windows[1].desktopVisible)
        #expect(windows[1].title == "claude\twith a tab")
    }

    @Test func refreshCoalesces() async throws {
        result = (0, "1\tA\ttrue\tx\tX\tt")
        let source = make()
        source.refresh()
        source.refresh()
        source.refresh()
        // Wait for the one query (the suite may run slowly), then a bit more to catch a second one.
        for _ in 0..<100 where runs == 0 { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(150))
        #expect(runs == 1)
        #expect(source.cached?.map(\.id) == [1])
    }

    @Test func failedRunKeepsCache() async {
        result = (0, "1\tA\ttrue\tx\tX\tt")
        let source = make()
        _ = await source.windowsNow()
        result = (1, "")
        #expect(await source.fetch() == nil)
        #expect(source.cached?.map(\.id) == [1])
    }

    @Test func windowsNowUsesCache() async {
        result = (0, "1\tA\ttrue\tx\tX\tt")
        let source = make()
        _ = await source.windowsNow()
        _ = await source.windowsNow()
        #expect(runs == 1)
    }
}

@MainActor @Suite struct WindowFocusTrackerTests {
    @Test func touchMovesToFrontAndCaps() {
        let tracker = WindowFocusTracker()
        for id in UInt32(1)...301 { tracker.touch(id) }
        #expect(tracker.mru.count == 300)
        #expect(tracker.mru.first == 301)
        tracker.touch(200)
        #expect(tracker.mru.first == 200)
        #expect(tracker.mru.filter { $0 == 200 }.count == 1)
    }

    @Test func activationOrder() {
        let tracker = WindowFocusTracker()
        tracker.activated(bundleID: "a")
        tracker.activated(bundleID: "b")
        tracker.activated(bundleID: "a")
        #expect(tracker.appActivationOrder == ["a", "b"])
    }

    @MainActor private final class FakeApps {
        /// Attempts until the app answers, per pid.
        var answersAfter: [pid_t: Int] = [:]
        var attempts: [pid_t: Int] = [:]
        var detached = 0
        var pauses: [Duration] = []

        func tracker() -> WindowFocusTracker {
            WindowFocusTracker(
                registration: .init(
                    attach: { [self] pid in
                        attempts[pid, default: 0] += 1
                        return attempts[pid, default: 0] > answersAfter[pid, default: 0] ? NSObject() : nil
                    },
                    detach: { [self] _ in detached += 1 }),
                pause: { [self] in pauses.append($0) })
        }
    }

    /// Yields until the tracker's retry task has run out.
    private func settle(_ done: () -> Bool) async {
        for _ in 0..<200 where !done() { await Task.yield() }
    }

    @Test func anAppThatAnswersIsFollowedAtOnce() {
        let apps = FakeApps()
        let tracker = apps.tracker()
        tracker.observe(pid: 10)
        #expect(tracker.observedPIDs == [10])
        #expect(apps.attempts[10] == 1)
        tracker.observe(pid: 10)
        #expect(apps.attempts[10] == 1)
    }

    /// Just launched, Accessibility not up yet: it used to be dropped for good.
    @Test func anAppThatDoesNotAnswerYetIsAskedAgain() async {
        let apps = FakeApps()
        apps.answersAfter[10] = 2
        let tracker = apps.tracker()
        tracker.observe(pid: 10)
        #expect(tracker.observedPIDs.isEmpty)
        await settle { tracker.observedPIDs == [10] }
        #expect(tracker.observedPIDs == [10])
        #expect(apps.attempts[10] == 3)
        #expect(apps.pauses == Array(WindowFocusTracker.retryDelays.prefix(2)))
    }

    @Test func retriesEndAfterTheLastDelay() async {
        let apps = FakeApps()
        apps.answersAfter[10] = .max
        let tracker = apps.tracker()
        tracker.observe(pid: 10)
        await settle { apps.pauses.count == WindowFocusTracker.retryDelays.count }
        await settle { false }
        #expect(apps.attempts[10] == WindowFocusTracker.retryDelays.count + 1)
        #expect(tracker.observedPIDs.isEmpty)
        // Asked again when the app is activated later.
        apps.answersAfter[10] = 0
        tracker.observe(pid: 10)
        #expect(tracker.observedPIDs == [10])
    }

    @Test func anAppThatQuitIsNotAskedAgain() async {
        let apps = FakeApps()
        apps.answersAfter[10] = .max
        let tracker = apps.tracker()
        tracker.observe(pid: 10)
        tracker.forget(pid: 10)
        await settle { false }
        #expect(apps.attempts[10] == 1)
    }

    @Test func stoppingLetsGoOfEveryApp() {
        let apps = FakeApps()
        let tracker = apps.tracker()
        tracker.observe(pid: 10)
        tracker.observe(pid: 11)
        tracker.stop()
        #expect(apps.detached == 2)
        #expect(tracker.observedPIDs.isEmpty)
        tracker.observe(pid: 12)
        #expect(tracker.observedPIDs.isEmpty)
    }
}
