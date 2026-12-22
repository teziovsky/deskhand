import AppKit
import DeskhandCore

extension LayoutExecutor.Deps {
    static var live: LayoutExecutor.Deps { LayoutExecutor.Deps(
        apps: { LayoutApp.running() },
        windows: { pid in
            await offMain {
                AXWindows.windows(pid: pid)
                    .filter { AXWindows.isStandard($0) && !AXWindows.isMinimized($0) }
                    .compactMap(AXWindows.windowID)
            }
        },
        aerospace: { await AeroSpaceLayoutState.live() },
        move: { window, workspace in
            _ = await AeroSpaceSource.cli(["move-node-to-workspace", "--window-id", String(window), workspace])
            // AeroSpace lays the moved window out right after answering; a frame set sooner would be lost.
            try? await Task.sleep(for: .milliseconds(60))
        },
        setFrame: { pid, window, frame in
            let rect = ZoneGeometry.axRect(fromAppKit: frame, mainHeight: CurrentDisplays.mainHeight)
            return await offMain {
                guard let element = AXWindows.window(pid: pid, id: window) else { return false }
                return AXWindows.setFrame(element, rect)
            }
        },
        launch: { bundleID in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return false }
            let configuration = NSWorkspace.OpenConfiguration()
            // Also for a running app: the reopen event makes it show a window (no activation needed).
            configuration.activates = false
            NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            return true
        },
        pause: { try? await Task.sleep(for: $0) },
        minimize: { pid, window in
            await offMain {
                if let element = AXWindows.window(pid: pid, id: window) { AXWindows.setMinimized(element, true) }
            }
        },
        hide: { pid in NSRunningApplication(processIdentifier: pid)?.hide() }) }
}

/// Runs Accessibility calls to another app off the main thread: each one waits for that app's answer.
@concurrent nonisolated private func offMain<T: Sendable>(_ work: @Sendable () -> T) async -> T {
    work()
}

extension LayoutApp {
    /// Regular apps (with a Dock icon), this one aside.
    static func running() -> [LayoutApp] {
        let own = Bundle.main.bundleIdentifier
        return NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, let bundleID = app.bundleIdentifier, bundleID != own else {
                return nil
            }
            return LayoutApp(pid: app.processIdentifier, bundleID: bundleID, name: app.localizedName ?? bundleID)
        }
    }
}
