import CoreGraphics
import Testing
@testable import DeskhandCore

@Suite struct NotchGeometryTests {
    private let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169)
    private let left = CGRect(x: 0, y: 1137, width: 798, height: 32)
    private let right = CGRect(x: 1002, y: 1137, width: 798, height: 32)

    @Test func notchBetweenTheAuxiliaryAreas() {
        #expect(NotchGeometry.notch(screen: screen, leftArea: left, rightArea: right)
            == CGRect(x: 798, y: 1137, width: 204, height: 32))
    }

    @Test func noNotchWithoutAreas() {
        #expect(NotchGeometry.notch(screen: screen, leftArea: nil, rightArea: right) == nil)
        #expect(NotchGeometry.notch(screen: screen, leftArea: left, rightArea: nil) == nil)
    }

    @Test func windowLeavesRoomForTheGlow() {
        let notch = CGRect(x: 798, y: 1137, width: 204, height: 32)
        // Room below the notch for the lit part with the tray (the notch itself shows nothing).
        #expect(NotchGeometry.windowFrame(notch: notch) == CGRect(x: 758, y: 1081, width: 284, height: 88))
    }
}
