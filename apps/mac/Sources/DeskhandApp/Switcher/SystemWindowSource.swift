import AppKit
import ApplicationServices
import DeskhandCore

/// What the window server draws right now (normal window layer), by window id. Thread-safe (CoreGraphics only).
nonisolated enum OnScreenWindows {
    struct Info: Sendable {
        let pid: pid_t
        /// Global coordinates with the origin at the top left of the main display.
        let bounds: CGRect
    }

    static func current() -> [UInt32: Info] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        var result: [UInt32: Info] = [:]
        for info in list where (info[kCGWindowLayer as String] as? Int) == 0 {
            guard let number = info[kCGWindowNumber as String] as? UInt32,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let boundsInfo = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsInfo) else { continue }
            result[number] = Info(pid: pid, bounds: bounds)
        }
        return result
    }

    /// The display whose bounds hold the centre of `bounds`.
    static func screenID(for bounds: CGRect) -> UInt32? {
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        return activeDisplays().first { CGDisplayBounds($0).contains(centre) }
    }

    private static func activeDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return [] }
        return Array(displays.prefix(Int(count)))
    }
}

extension OnScreenWindows {
    /// The display under the mouse pointer.
    @MainActor static func pointerScreenID() -> UInt32? {
        let location = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(location) }.flatMap(displayID)
    }

    @MainActor static func displayID(_ screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

/// A window as Accessibility describes it (a value, for the off-main reading and for tests).
struct AXWindowInfo: Sendable {
    let id: UInt32
    let title: String
    let isStandard: Bool
    let isMinimized: Bool
}

/// A running app as the catalog needs it (a value, so the slow reading can happen off the main thread).
struct RunningApp: Sendable {
    let pid: pid_t
    let bundleID: String
    let name: String
    let isHidden: Bool
}

/// The switcher's windows: from AeroSpace while it runs (workspaces), else from macOS (Accessibility plus
/// the window server). The list is kept in memory: ⌘⇥ shows it at once, and `refresh` reads it again off the
/// main thread (Accessibility answers from some apps take tens of milliseconds each).
final class WindowCatalog {
    let aerospace: AeroSpaceSource
    private(set) var cached: [SwitcherWindow]?
    private var generation = 0

    init(aerospace: AeroSpaceSource = AeroSpaceSource()) {
        self.aerospace = aerospace
    }

    var usesAeroSpace: Bool { AeroSpaceSource.isRunning }

    /// Reads everything again (AeroSpace's list too) and keeps the result.
    @discardableResult
    func refresh() async -> [SwitcherWindow] {
        let apps = NSWorkspace.shared.runningApplications.compactMap { app -> RunningApp? in
            // This app counts only while its settings window makes it a regular app (ForegroundPresence).
            guard app.activationPolicy == .regular, let bundleID = app.bundleIdentifier else { return nil }
            return RunningApp(pid: app.processIdentifier, bundleID: bundleID, name: app.localizedName ?? bundleID,
                              isHidden: app.isHidden)
        }
        let listed: [SwitcherWindow]?
        if usesAeroSpace {
            listed = await aerospace.fetch() ?? aerospace.cached
        } else {
            aerospace.clear()
            listed = nil
        }
        let windows = await Task.detached(priority: .userInitiated) {
            Self.read(listed: listed, apps: apps)
        }.value
        cached = windows
        return windows
    }

    /// Something moved (focus, a workspace, an app): read again soon; several events make one refresh.
    func refreshSoon() {
        generation += 1
        let mine = generation
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard let self, mine == generation else { return }
            await refresh()
        }
    }

    func clear() {
        generation += 1
        cached = nil
        aerospace.clear()
    }

    nonisolated private static func read(listed: [SwitcherWindow]?, apps: [RunningApp]) -> [SwitcherWindow] {
        let onScreen = OnScreenWindows.current()
        var windows = listed.map { enrich($0, onScreen: onScreen, apps: apps) }
            ?? systemWindows(onScreen: onScreen, apps: apps)
        if listed != nil {
            // AeroSpace does not list minimized windows: ask Accessibility for apps it shows without windows.
            var listedApps = Set(windows.map(\.bundleID))
            // An app can run as two processes with one bundle id: ask each bundle once.
            for app in apps where listedApps.insert(app.bundleID).inserted {
                let infos = AXWindows.windows(pid: app.pid).compactMap { element -> AXWindowInfo? in
                    AXWindows.windowID(element).map {
                        AXWindowInfo(id: $0, title: AXWindows.title(element), isStandard: AXWindows.isStandard(element),
                                     isMinimized: AXWindows.isMinimized(element))
                    }
                }
                windows += minimizedRows(app: app, axWindows: infos)
            }
        }
        let withWindows = Set(windows.map(\.bundleID))
        windows += apps.filter { !withWindows.contains($0.bundleID) }.map {
            .windowlessApp(pid: $0.pid, bundleID: $0.bundleID, appName: $0.name)
        }
        return windows
    }

    /// An app's minimized standard windows as rows (they show at the end of the list, like macOS's own).
    nonisolated static func minimizedRows(app: RunningApp, axWindows: [AXWindowInfo]) -> [SwitcherWindow] {
        axWindows.filter { $0.isStandard && $0.isMinimized }.map {
            SwitcherWindow(
                id: $0.id, pid: app.pid, bundleID: app.bundleID, appName: app.name, title: $0.title,
                desktopVisible: true, isOnScreen: false, isMinimized: true, appHidden: app.isHidden)
        }
    }

    /// AeroSpace also lists an app's floating panels (a notch island, a handle at the screen edge): not windows to
    /// switch to. A window without a known subrole stays.
    nonisolated static func withoutPanels(
        _ windows: [SwitcherWindow], subroles: [UInt32: String]
    ) -> [SwitcherWindow] {
        windows.filter { window in
            guard let subrole = subroles[window.id] else { return true }
            return subrole != kAXFloatingWindowSubrole && subrole != kAXSystemFloatingWindowSubrole
        }
    }

    /// AeroSpace's list without panels, plus process ids, what is on screen, the screen, and live titles and tabs
    /// for windows on screen (the only ones whose tabs matter for folding).
    nonisolated private static func enrich(
        _ listed: [SwitcherWindow], onScreen: [UInt32: OnScreenWindows.Info], apps: [RunningApp]
    ) -> [SwitcherWindow] {
        let byBundle = Dictionary(apps.map { ($0.bundleID, $0) }, uniquingKeysWith: { first, _ in first })
        var elements: [pid_t: [UInt32: AXUIElement]] = [:]
        var subroles: [UInt32: String] = [:]
        let rows = listed.map { window in
            var window = window
            let app = byBundle[window.bundleID]
            let info = onScreen[window.id]
            window.pid = info?.pid ?? app?.pid ?? 0
            window.isOnScreen = info != nil
            window.screenID = info.flatMap { OnScreenWindows.screenID(for: $0.bounds) }
            window.appHidden = app?.isHidden ?? false
            // Panels float above the normal layer, so `onScreen` lacks them: windows it lacks are asked about too.
            if window.pid != 0, elements[window.pid] == nil {
                elements[window.pid] = Dictionary(
                    AXWindows.windows(pid: window.pid).compactMap { element in
                        AXWindows.windowID(element).map { ($0, element) }
                    }, uniquingKeysWith: { first, _ in first })
            }
            guard let element = elements[window.pid]?[window.id] else { return window }
            subroles[window.id] = AXWindows.subrole(element)
            if info != nil {
                let title = AXWindows.title(element)
                if !title.isEmpty { window.title = title }
                window.tabCount = AXWindows.tabCount(element)
            }
            return window
        }
        return withoutPanels(rows, subroles: subroles)
    }

    /// Without AeroSpace: every standard window Accessibility reports; "visible desktops" means on screen.
    nonisolated private static func systemWindows(
        onScreen: [UInt32: OnScreenWindows.Info], apps: [RunningApp]
    ) -> [SwitcherWindow] {
        apps.flatMap { app -> [SwitcherWindow] in
            AXWindows.windows(pid: app.pid).compactMap { element in
                guard AXWindows.isStandard(element), let id = AXWindows.windowID(element) else { return nil }
                let info = onScreen[id]
                let minimized = AXWindows.isMinimized(element)
                let badge: String? = if info != nil {
                    nil
                } else if minimized {
                    String(localized: "min", bundle: .module)
                } else if app.isHidden {
                    String(localized: "hidden", bundle: .module)
                } else {
                    String(localized: "other", bundle: .module)
                }
                return SwitcherWindow(
                    id: id, pid: app.pid, bundleID: app.bundleID, appName: app.name,
                    title: AXWindows.title(element), desktopVisible: info != nil, isOnScreen: info != nil,
                    isMinimized: minimized, appHidden: app.isHidden,
                    tabCount: info != nil ? AXWindows.tabCount(element) : 1,
                    screenID: info.flatMap { OnScreenWindows.screenID(for: $0.bounds) }, badge: badge)
            }
        }
    }
}
