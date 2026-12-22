import CoreGraphics
import Testing
import DeskhandCore
@testable import DeskhandApp

@MainActor @Suite struct LayoutDisplaysTests {
    static let builtInKey = DisplayKey(vendor: 0x610, model: 1, serial: 0)
    static let twinKey = DisplayKey(vendor: 9, model: 9, serial: 0)

    static func screen(_ key: DisplayKey, _ name: String, x: CGFloat, number: Int, builtIn: Bool = false)
        -> CurrentDisplays.Screen {
        let frame = CGRect(x: x, y: 0, width: 1920, height: 1080)
        return .init(
            key: key, name: name, isBuiltIn: builtIn, frame: frame,
            visible: CGRect(x: x, y: 0, width: 1920, height: 1050), screenNumber: number)
    }

    @Test func currentDisplaysSortedAndIndexed() {
        let current = CurrentDisplays([
            Self.screen(Self.builtInKey, "Built-in Retina Display", x: 0, number: 1, builtIn: true),
            Self.screen(Self.twinKey, "Twin", x: 1920, number: 3),
            Self.screen(Self.twinKey, "Twin", x: -1920, number: 2)
        ])
        #expect(current.displays.map(\.name) == ["Twin", "Built-in Retina Display", "Twin"])
        #expect(current.displays.map(\.index) == [0, 0, 1])
        #expect(current.screenNumbers == [2, 1, 3])
        #expect(current.displayIndex(for: CGRect(x: 2000, y: 100, width: 300, height: 300)) == 2)
        #expect(current.title.hasSuffix("+ Twin"))
    }

    @Test func parsesWorkspaceMonitors() {
        let state = AeroSpaceLayoutState.parse(
            workspaces: "L1\t2\ttrue\nL2\t2\tfalse\n1\t1\ttrue\n",
            windows: "42\tL2\tcom.tinyspeck.slackmacgap\tSlack\n7\t1\tcom.apple.Safari\tSafari\n")
        #expect(state.workspaceScreens == ["L1": 2, "L2": 2, "1": 1])
        #expect(state.visible == ["L1", "1"])
        #expect(state.workspace(of: 42) == "L2")
        #expect(state.windows.last?.appName == "Safari")
    }
}
