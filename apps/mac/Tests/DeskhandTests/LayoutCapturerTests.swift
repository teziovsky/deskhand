import CoreGraphics
import Testing
import DeskhandCore
@testable import DeskhandApp

@MainActor @Suite struct LayoutCapturerTests {
    let current = CurrentDisplays([
        .init(key: DisplayKey(vendor: 1, model: 1, serial: 0), name: "Built-in", isBuiltIn: true,
              frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
              visible: CGRect(x: 0, y: 0, width: 1512, height: 945), screenNumber: 1)
    ])

    func window(_ bundleID: String, _ frame: CGRect?, workspace: String? = "1") -> CapturedWindow {
        CapturedWindow(bundleID: bundleID, appName: bundleID.capitalized, frame: frame, display: 0,
                       workspace: workspace)
    }

    @Test func visibleWindowsSnapToZones() {
        let windows = [
            window("safari", CGRect(x: 0, y: 0, width: 1512, height: 945)),
            window("slack", CGRect(x: 0, y: 0, width: 756, height: 945)),
            window("notes", CGRect(x: 100, y: 100, width: 400, height: 300))
        ]
        let all = Set(windows.map(\.bundleID))
        let snapped = LayoutCapturer.variant(from: windows, current: current, snap: true, include: all)
        #expect(snapped.placements.map(\.zone).prefix(2) == [.full, .left])
        if case .frame = snapped.placements[2].zone {} else { Issue.record("a small window keeps its frame") }
        let exact = LayoutCapturer.variant(from: windows, current: current, snap: false, include: all)
        #expect(exact.placements[0].zone == .frame(x: 0, y: 0, width: 1, height: 1))
        #expect(exact.displays == current.displays)
        #expect(exact.placements[1].workspace == "1")
    }

    @Test func hiddenWorkspaceBecomesKeep() {
        let variant = LayoutCapturer.variant(
            from: [window("slack", nil, workspace: "3")], current: current, snap: true, include: ["slack"])
        #expect(variant.placements.first?.zone == .keep)
        #expect(variant.placements.first?.workspace == "3")
    }

    @Test func oneEntryPerApp() {
        let windows = [
            window("safari", CGRect(x: 0, y: 0, width: 756, height: 945)),
            window("safari", CGRect(x: 0, y: 0, width: 1512, height: 945))
        ]
        let variant = LayoutCapturer.variant(from: windows, current: current, snap: true, include: ["safari"])
        #expect(variant.placements.count == 1)
        #expect(variant.placements.first?.zone == .left)
    }

    @Test func excludedAppsLeftOut() {
        let windows = [window("safari", CGRect(x: 0, y: 0, width: 1512, height: 945)), window("slack", nil)]
        let variant = LayoutCapturer.variant(from: windows, current: current, snap: true, include: ["slack"])
        #expect(variant.placements.map(\.bundleID) == ["slack"])
    }
}
