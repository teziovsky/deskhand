import CoreGraphics
import Testing
import DeskhandCore
@testable import DeskhandApp

@MainActor @Suite final class LayoutExecutorTests {
    static let builtIn = DisplayKey(vendor: 1, model: 1, serial: 0)
    static let asus = DisplayKey(vendor: 2, model: 2, serial: 0)

    var apps = [
        LayoutApp(pid: 10, bundleID: "safari", name: "Safari"), LayoutApp(pid: 20, bundleID: "slack", name: "Slack")
    ]
    var windows: [pid_t: [UInt32]] = [10: [100, 101], 20: [200]]
    var aerospace: AeroSpaceLayoutState?
    var moves: [(UInt32, String)] = []
    var frames: [UInt32: CGRect] = [:]
    var launched: [String] = []
    var hidden: [pid_t] = []
    var minimized: [UInt32] = []
    var pauses: [Duration] = []
    /// What a launch brings up: the app and its windows.
    var opens: [String: (LayoutApp, [UInt32])] = [:]

    /// Asus (2560×1440) on the left at x 0, built-in (1512×982) on the right.
    let current = CurrentDisplays([
        .init(key: asus, name: "PA278CGV", isBuiltIn: false, frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
              visible: CGRect(x: 0, y: 0, width: 2560, height: 1410), screenNumber: 2),
        .init(key: builtIn, name: "Built-in", isBuiltIn: true,
              frame: CGRect(x: 2560, y: 0, width: 1512, height: 982),
              visible: CGRect(x: 2560, y: 0, width: 1512, height: 945), screenNumber: 1)
    ])

    func executor() -> LayoutExecutor {
        LayoutExecutor(deps: .init(
            apps: { [unowned self] in apps },
            windows: { [unowned self] in windows[$0] ?? [] },
            aerospace: { [unowned self] in aerospace },
            move: { [unowned self] in moves.append(($0, $1)) },
            setFrame: { [unowned self] _, window, frame in
                frames[window] = frame
                return true
            },
            launch: { [unowned self] in
                launched.append($0)
                if let (app, appWindows) = opens[$0] {
                    if !apps.contains(app) { apps.append(app) }
                    windows[app.pid] = appWindows
                }
                return true
            },
            pause: { [unowned self] in pauses.append($0) },
            minimize: { [unowned self] in minimized.append($1) },
            hide: { [unowned self] in hidden.append($0) }))
    }

    func match(_ placements: [Placement], exact: Bool = true) -> LayoutMatch {
        LayoutMatch(
            variant: LayoutVariant(displays: current.displays, placements: placements), displayMap: [0: 0, 1: 1],
            exact: exact)
    }

    func layout(others: WindowLayout.OthersPolicy = .leave) -> WindowLayout { WindowLayout(name: "W", others: others) }

    @Test func placesVisibleWindowFrame() async {
        let report = await executor().run(
            layout(), match: match([Placement(bundleID: "safari", appName: "Safari", display: 1, zone: .left)]),
            current: current)
        #expect(report.arranged == ["Safari"])
        #expect(frames == [100: CGRect(x: 2560, y: 0, width: 756, height: 945)])
    }

    @Test func hiddenWorkspaceFrameIsPending() async {
        aerospace = AeroSpaceLayoutState(workspaceScreens: ["L1": 2, "L2": 2], visible: ["L1"])
        let report = await executor().run(
            layout(), match: match([Placement(bundleID: "slack", appName: "Slack", display: 1, workspace: "L2",
                                              zone: .full)]),
            current: current)
        #expect(moves.map(\.0) == [200])
        #expect(moves.map(\.1) == ["L2"])
        #expect(frames.isEmpty)
        #expect(report.pending == 1)
    }

    @Test func pendingAppliedWhenWorkspaceShows() async {
        aerospace = AeroSpaceLayoutState(workspaceScreens: ["L1": 2, "L2": 2], visible: ["L1"])
        let executor = executor()
        _ = await executor.run(
            layout(), match: match([Placement(bundleID: "slack", appName: "Slack", display: 1, workspace: "L2",
                                              zone: .full)]),
            current: current)
        await executor.workspaceChanged()
        #expect(frames.isEmpty)
        aerospace?.visible = ["L2"]
        await executor.workspaceChanged()
        // The workspace's display (Asus, screen 2) wins over `display: 1`.
        #expect(frames == [200: CGRect(x: 0, y: 0, width: 2560, height: 1410)])
        #expect(executor.pendingCount == 0)
    }

    @Test func missingAppIsLaunchedThenArranged() async {
        opens["ghostty"] = (LayoutApp(pid: 30, bundleID: "ghostty", name: "Ghostty"), [300])
        var opening: [String] = []
        let report = await executor().run(
            layout(), match: match([
                Placement(bundleID: "ghostty", appName: "Ghostty", display: 0, zone: .full, launch: true),
                Placement(bundleID: "safari", appName: "Safari", display: 0, zone: .full)
            ]), current: current, opening: { opening = $0 })
        #expect(launched == ["ghostty"])
        #expect(opening == ["Ghostty"])
        #expect(report.launched == ["Ghostty"])
        #expect(report.arranged == ["Ghostty", "Safari"])
        #expect(report.missing.isEmpty)
        #expect(frames[300] == current.visible[0])
        // The window showed at once: only the settle pause.
        #expect(pauses == [LayoutExecutor.settleDelay])
    }

    @Test func runningAppWithoutWindowIsReopened() async {
        windows[20] = []
        opens["slack"] = (LayoutApp(pid: 20, bundleID: "slack", name: "Slack"), [200])
        let report = await executor().run(
            layout(), match: match([
                Placement(bundleID: "slack", appName: "Slack", display: 0, zone: .full, launch: true)
            ]), current: current)
        #expect(launched == ["slack"])
        #expect(report.arranged == ["Slack"])
        #expect(frames[200] == current.visible[0])
    }

    @Test func launchedAppWithoutWindowTimesOut() async {
        let report = await executor().run(
            layout(), match: match([
                Placement(bundleID: "ghostty", appName: "Ghostty", display: 0, zone: .full, launch: true)
            ]), current: current)
        #expect(report.launched == ["Ghostty"])
        #expect(report.missing == ["Ghostty"])
        #expect(pauses.count == Int(LayoutExecutor.launchTimeout / LayoutExecutor.pollInterval) + 1)
    }

    @Test func runningAppsDoNotWait() async {
        _ = await executor().run(
            layout(), match: match([Placement(bundleID: "safari", appName: "Safari", display: 0, zone: .full,
                                              launch: true)]),
            current: current)
        #expect(launched.isEmpty)
        #expect(pauses.isEmpty)
    }

    @Test func missingAppWithoutLaunchIsReported() async {
        windows[20] = []
        let report = await executor().run(
            layout(), match: match([
                Placement(bundleID: "ghostty", appName: "Ghostty", display: 0, zone: .full),
                Placement(bundleID: "slack", appName: "Slack", display: 0, zone: .full)
            ]), current: current)
        #expect(launched.isEmpty)
        #expect(report.missing == ["Ghostty", "Slack"])
    }

    @Test func withoutAeroSpaceUsesDisplay() async {
        _ = await executor().run(
            layout(), match: match([Placement(bundleID: "safari", appName: "Safari", display: 0, workspace: "L1",
                                              zone: .right)]),
            current: current)
        #expect(moves.isEmpty)
        #expect(frames == [100: CGRect(x: 1280, y: 0, width: 1280, height: 1410)])
    }

    @Test func closestVariantIgnoresWorkspace() async {
        aerospace = AeroSpaceLayoutState(workspaceScreens: ["1": 1, "L1": 2], visible: ["1", "L1"])
        _ = await executor().run(
            layout(), match: match([Placement(bundleID: "safari", appName: "Safari", display: 1, workspace: "L9",
                                              zone: .full)], exact: false),
            current: current)
        #expect(moves.isEmpty)
        #expect(frames[100] == current.visible[1])
    }

    @Test func keepZoneOnlyMoves() async {
        aerospace = AeroSpaceLayoutState(workspaceScreens: ["L1": 2], visible: ["L1"])
        let report = await executor().run(
            layout(), match: match([Placement(bundleID: "safari", appName: "Safari", display: 0, workspace: "L1",
                                              zone: .keep)]),
            current: current)
        #expect(moves.map(\.0) == [100, 101])
        #expect(frames.isEmpty)
        #expect(report.arranged == ["Safari"])
    }

    @Test func othersAreHiddenOrMinimized() async {
        _ = await executor().run(
            layout(others: .hide),
            match: match([Placement(bundleID: "safari", appName: "Safari", display: 0, zone: .full)]),
            current: current)
        #expect(hidden == [20])
        _ = await executor().run(
            layout(others: .minimize),
            match: match([Placement(bundleID: "safari", appName: "Safari", display: 0, zone: .full)]),
            current: current)
        #expect(minimized == [200])
    }
}
