import AppKit
import DeskhandCore

/// One window found when capturing.
struct CapturedWindow: Equatable, Identifiable {
    let bundleID: String
    let appName: String
    /// AppKit; nil for a window on a hidden AeroSpace workspace (parked off screen).
    let frame: CGRect?
    /// Index into `CurrentDisplays.displays`.
    let display: Int
    let workspace: String?

    var id: String { bundleID }
    var visible: Bool { frame != nil }
}

/// Turns the windows on screen now into a layout variant (spec "Zapis").
enum LayoutCapturer {
    /// One per app: the first window found (front to back) wins.
    static func firstPerApp(_ windows: [CapturedWindow]) -> [CapturedWindow] {
        var seen: Set<String> = []
        return windows.filter { seen.insert($0.bundleID).inserted }
    }

    static func variant(
        from windows: [CapturedWindow], current: CurrentDisplays, snap: Bool, include: Set<String>
    ) -> LayoutVariant {
        let placements = firstPerApp(windows).filter { include.contains($0.bundleID) }.map { window in
            let zone = window.frame.map { ZoneGeometry.zone(for: $0, in: current.visible[window.display], snap: snap) }
            return Placement(
                bundleID: window.bundleID, appName: window.appName, display: window.display,
                workspace: window.workspace, zone: zone ?? .keep)
        }
        return LayoutVariant(displays: current.displays, placements: placements)
    }

    /// What the window server shows, front to back, plus (with AeroSpace) windows on hidden workspaces.
    static func live(current: CurrentDisplays) async -> [CapturedWindow] {
        let aerospace = await AeroSpaceLayoutState.live()
        let apps = Dictionary(LayoutApp.running().map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let mainHeight = CurrentDisplays.mainHeight
        var found: [CapturedWindow] = []
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        for info in list where (info[kCGWindowLayer as String] as? Int) == 0 {
            guard let number = info[kCGWindowNumber as String] as? UInt32,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, let app = apps[pid],
                  let boundsInfo = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsInfo),
                  bounds.width >= 80, bounds.height >= 80 else { continue }
            let workspace = aerospace?.workspace(of: number)
            // AeroSpace parks windows of hidden workspaces in a screen corner, still "on screen": added below.
            if let workspace, aerospace?.visible.contains(workspace) == false { continue }
            let frame = ZoneGeometry.appKitRect(fromAX: bounds, mainHeight: mainHeight)
            guard let display = current.displayIndex(for: frame) else { continue }
            found.append(CapturedWindow(
                bundleID: app.bundleID, appName: app.name, frame: frame, display: display, workspace: workspace))
        }
        guard let aerospace else { return found }
        let running = Set(apps.values.map(\.bundleID))
        for window in aerospace.windows where !aerospace.visible.contains(window.workspace)
            && running.contains(window.bundleID) {
            guard let screen = aerospace.workspaceScreens[window.workspace],
                  let display = current.screenNumbers.firstIndex(of: screen) else { continue }
            found.append(CapturedWindow(
                bundleID: window.bundleID, appName: window.appName, frame: nil, display: display,
                workspace: window.workspace))
        }
        return found
    }
}
