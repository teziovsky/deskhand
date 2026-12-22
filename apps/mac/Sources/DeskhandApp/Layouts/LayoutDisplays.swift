import AppKit
import DeskhandCore

/// The connected displays, left to right, with what arranging needs.
struct CurrentDisplays: Equatable {
    struct Screen: Equatable {
        let key: DisplayKey
        let name: String
        let isBuiltIn: Bool
        /// AppKit.
        let frame: CGRect
        /// The frame without menu bar and Dock.
        let visible: CGRect
        /// 1-based place in `NSScreen.screens` (AeroSpace's `monitor-appkit-nsscreen-screens-id`).
        let screenNumber: Int
    }

    let displays: [LayoutDisplay]
    let visible: [CGRect]
    let frames: [CGRect]
    let screenNumbers: [Int]

    init(_ screens: [Screen]) {
        let sorted = screens.sorted { ($0.frame.minX, -$0.frame.maxY) < ($1.frame.minX, -$1.frame.maxY) }
        var seen: [DisplayKey: Int] = [:]
        displays = sorted.map { screen in
            let index = seen[screen.key, default: 0]
            seen[screen.key] = index + 1
            return LayoutDisplay(
                key: screen.key, index: index, name: screen.name, isBuiltIn: screen.isBuiltIn,
                width: screen.frame.width, height: screen.frame.height)
        }
        visible = sorted.map(\.visible)
        frames = sorted.map(\.frame)
        screenNumbers = sorted.map(\.screenNumber)
    }

    /// The display whose frame holds the middle of `rect` (AppKit), else the one it overlaps most.
    func displayIndex(for rect: CGRect) -> Int? {
        let middle = CGPoint(x: rect.midX, y: rect.midY)
        if let index = frames.firstIndex(where: { $0.contains(middle) }) { return index }
        let overlaps = frames.enumerated().map { ($0.offset, $0.element.intersection(rect)) }
            .filter { !$0.1.isNull }
        return overlaps.max { $0.1.width * $0.1.height < $1.1.width * $1.1.height }?.0
    }

    /// A short name for the set, e.g. "Built-in + PA278CGV".
    var title: String { Self.title(displays) }

    static func title(_ displays: [LayoutDisplay]) -> String {
        displays.map { $0.isBuiltIn ? String(localized: "Built-in", bundle: .module) : $0.name }
            .joined(separator: " + ")
    }

    /// The displays connected now.
    static func live() -> CurrentDisplays {
        let descriptions = DisplaySystem.descriptions()
        let screens = NSScreen.screens.enumerated().compactMap { offset, screen -> Screen? in
            guard let description = descriptions.first(where: { $0.frame == screen.frame }) else { return nil }
            return Screen(
                key: description.key, name: description.name, isBuiltIn: description.isBuiltIn,
                frame: screen.frame, visible: screen.visibleFrame, screenNumber: offset + 1)
        }
        return CurrentDisplays(screens)
    }

    /// Accessibility puts y = 0 at the top of the main (first) screen.
    @MainActor static var mainHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }
}

/// What AeroSpace knows: where each workspace is, which are visible, and every window's workspace.
struct AeroSpaceLayoutState: Equatable {
    struct Window: Equatable {
        let id: UInt32
        let workspace: String
        let bundleID: String
        let appName: String
    }

    /// Workspace → screen number (see `CurrentDisplays.Screen.screenNumber`).
    var workspaceScreens: [String: Int] = [:]
    var visible: Set<String> = []
    var windows: [Window] = []

    func workspace(of window: UInt32) -> String? { windows.first { $0.id == window }?.workspace }

    static let workspaceFormat = "%{workspace}\t%{monitor-appkit-nsscreen-screens-id}\t%{workspace-is-visible}"
    static let windowFormat = "%{window-id}\t%{workspace}\t%{app-bundle-id}\t%{app-name}"

    static func parse(workspaces: String, windows: String) -> AeroSpaceLayoutState {
        var state = AeroSpaceLayoutState()
        for line in workspaces.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 3 else { continue }
            if let screen = Int(fields[1]) { state.workspaceScreens[fields[0]] = screen }
            if fields[2] == "true" { state.visible.insert(fields[0]) }
        }
        state.windows = windows.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 4, let id = UInt32(fields[0]) else { return nil }
            return Window(
                id: id, workspace: fields[1], bundleID: fields[2], appName: fields[3...].joined(separator: "\t"))
        }
        return state
    }

    /// Nil when AeroSpace does not run or does not answer.
    static func live(run: AeroSpaceSource.Runner = AeroSpaceSource.cli) async -> AeroSpaceLayoutState? {
        guard AeroSpaceSource.isRunning else { return nil }
        let workspaces = await run(["list-workspaces", "--all", "--format", workspaceFormat])
        guard workspaces.status == 0 else { return nil }
        let windows = await run(["list-windows", "--all", "--format", windowFormat])
        return parse(workspaces: workspaces.output, windows: windows.status == 0 ? windows.output : "")
    }
}
