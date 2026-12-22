import AppKit
import os
import DeskhandCore

/// A running app as the executor sees it.
struct LayoutApp: Equatable {
    let pid: pid_t
    let bundleID: String
    let name: String
}

/// What arranging did, for the overlay.
struct ArrangeReport: Equatable {
    var arranged: [String] = []
    /// Opened (or, running without a window, reopened) by this run (arranged once their window showed, else also in `missing`).
    var launched: [String] = []
    /// Not running (and not set to open), without windows, or opened without a window in time.
    var missing: [String] = []
    /// Windows that get their place when their workspace shows.
    var pending = 0
}

/// Puts each app of a variant on its workspace, display and zone (spec "Wykonanie").
final class LayoutExecutor {
    struct Deps {
        /// Running regular apps.
        var apps: () -> [LayoutApp]
        /// The app's standard, not minimized windows, front first. Asynchronous, like `setFrame` and
        /// `minimize`: these ask the other app through Accessibility, and an app that is starting or hung
        /// answers late; the app waits for it off the main thread.
        var windows: (pid_t) async -> [UInt32]
        /// Nil without AeroSpace.
        var aerospace: () async -> AeroSpaceLayoutState?
        var move: (_ window: UInt32, _ workspace: String) async -> Void
        /// AppKit frame; false when the window refused.
        var setFrame: (pid_t, UInt32, CGRect) async -> Bool
        var launch: (String) -> Bool
        var pause: (Duration) async -> Void
        var minimize: (pid_t, UInt32) async -> Void
        var hide: (pid_t) -> Void
    }

    private struct Pending {
        let pid: pid_t
        let frame: CGRect
        let workspace: String
    }

    private static let log = Logger(subsystem: "com.teziovsky.deskhand", category: "Layouts")
    private let deps: Deps
    private var pending: [UInt32: Pending] = [:]
    private let ownBundleID = Bundle.main.bundleIdentifier

    /// How often and how long to wait for opened apps' first windows.
    static let pollInterval: Duration = .milliseconds(250)
    static let launchTimeout: Duration = .seconds(15)
    /// Apps restore their saved frame just after the first window shows; a frame set sooner would be lost.
    static let settleDelay: Duration = .milliseconds(800)

    init(deps: Deps) {
        self.deps = deps
    }

    var pendingCount: Int { pending.count }

    /// `opening` gets the names of the apps being opened before the run waits for their windows.
    func run(
        _ layout: WindowLayout, match: LayoutMatch, current: CurrentDisplays, opening: ([String]) -> Void = { _ in }
    ) async -> ArrangeReport {
        pending = [:]
        var report = ArrangeReport()
        var opened: Set<String> = []
        let running = deps.apps()
        for placement in match.variant.placements where placement.launch {
            // Running without a window (a dot in the Dock) counts as closed: opening it again shows a window.
            if await hasWindow(placement.bundleID, in: running) { continue }
            if deps.launch(placement.bundleID) {
                opened.insert(placement.bundleID)
                report.launched.append(placement.appName)
            }
        }
        if !opened.isEmpty {
            opening(report.launched)
            await waitForWindows(of: opened)
        }
        let aerospace = await deps.aerospace()
        let apps = deps.apps()
        for placement in match.variant.placements {
            guard let app = apps.first(where: { $0.bundleID == placement.bundleID }) else {
                report.missing.append(placement.appName)
                continue
            }
            let windows = await deps.windows(app.pid)
            guard let first = windows.first else {
                report.missing.append(placement.appName)
                continue
            }
            // Exact variant only: with the closest one the workspaces may not exist (spec).
            let workspace = match.exact && aerospace != nil ? placement.workspace : nil
            if let workspace {
                for window in windows { await deps.move(window, workspace) }
            }
            report.arranged.append(placement.appName)
            guard let display = targetDisplay(placement, workspace: workspace, aerospace, match, current),
                  let frame = ZoneGeometry.frame(zone: placement.zone, in: current.visible[display]) else { continue }
            if let aerospace, let shownOn = workspace ?? aerospace.workspace(of: first),
               !aerospace.visible.contains(shownOn) {
                // AeroSpace puts a window on a hidden workspace back where it was when the workspace shows.
                pending[first] = Pending(pid: app.pid, frame: frame, workspace: shownOn)
                report.pending += 1
            } else if !(await deps.setFrame(app.pid, first, frame)) {
                Self.log.info("\(placement.appName, privacy: .public) did not take its frame")
            }
        }
        await applyOthers(layout.others, keep: Set(match.variant.placements.map(\.bundleID)), apps: apps)
        return report
    }

    /// Waits until every opened app runs with a window (or the timeout), then lets them settle.
    private func waitForWindows(of bundleIDs: Set<String>) async {
        var waited: Duration = .zero
        while waited < Self.launchTimeout {
            let apps = deps.apps()
            var ready = true
            for id in bundleIDs where ready {
                ready = await hasWindow(id, in: apps)
            }
            if ready { break }
            await deps.pause(Self.pollInterval)
            waited += Self.pollInterval
        }
        await deps.pause(Self.settleDelay)
    }

    /// The app runs and shows at least one window.
    private func hasWindow(_ bundleID: String, in apps: [LayoutApp]) async -> Bool {
        guard let app = apps.first(where: { $0.bundleID == bundleID }) else { return false }
        return !(await deps.windows(app.pid)).isEmpty
    }

    /// AeroSpace said the visible workspaces changed: windows waiting for one that shows get their frame.
    func workspaceChanged() async {
        guard !pending.isEmpty, let state = await deps.aerospace() else { return }
        for (window, waiting) in pending where state.visible.contains(waiting.workspace) {
            pending[window] = nil
            _ = await deps.setFrame(waiting.pid, window, waiting.frame)
        }
    }

    /// With AeroSpace the workspace decides the display (AeroSpace can pin workspaces to monitors).
    private func targetDisplay(
        _ placement: Placement, workspace: String?, _ aerospace: AeroSpaceLayoutState?, _ match: LayoutMatch,
        _ current: CurrentDisplays
    ) -> Int? {
        if let workspace, let screen = aerospace?.workspaceScreens[workspace],
           let index = current.screenNumbers.firstIndex(of: screen) {
            return index
        }
        guard let index = match.displayMap[placement.display], current.visible.indices.contains(index) else {
            return nil
        }
        return index
    }

    private func applyOthers(_ policy: WindowLayout.OthersPolicy, keep: Set<String>, apps: [LayoutApp]) async {
        guard policy != .leave else { return }
        for app in apps where !keep.contains(app.bundleID) && app.bundleID != ownBundleID {
            switch policy {
            case .leave: break
            case .hide: deps.hide(app.pid)
            case .minimize:
                for window in await deps.windows(app.pid) { await deps.minimize(app.pid, window) }
            }
        }
    }
}
