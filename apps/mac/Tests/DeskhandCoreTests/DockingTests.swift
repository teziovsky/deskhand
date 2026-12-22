import CoreGraphics
import Testing
import DeskhandCore

/// Drag the floating shelf to a screen edge to dock it there.
@Suite struct DockingTests {
    private let screen = CGRect(x: 0, y: 0, width: 2560, height: 1410)

    @Test func theGlassTouchingAnEdgeDocksThere() {
        #expect(Docking.edge(glass: CGRect(x: 2300, y: 600, width: 260, height: 200), screen: screen) == .right)
        #expect(Docking.edge(glass: CGRect(x: -30, y: 600, width: 260, height: 200), screen: screen) == .left)
        #expect(Docking.edge(glass: CGRect(x: 900, y: 0, width: 260, height: 200), screen: screen) == .bottom)
    }

    @Test func awayFromTheEdgesNothingDocks() {
        #expect(Docking.edge(glass: CGRect(x: 2290, y: 600, width: 260, height: 200), screen: screen) == nil)
        #expect(Docking.edge(glass: CGRect(x: 900, y: 1200, width: 260, height: 210), screen: screen) == nil)
    }

    /// Dragged onto the monitor next to this screen: far past the edge is not "against" it.
    @Test func aGlassOnAnotherScreenDocksNowhere() {
        #expect(Docking.edge(glass: CGRect(x: -900, y: 600, width: 260, height: 200), screen: screen) == nil)
        #expect(Docking.edge(glass: CGRect(x: 3000, y: 600, width: 260, height: 200), screen: screen) == nil)
        #expect(Docking.edge(glass: CGRect(x: 900, y: -700, width: 260, height: 200), screen: screen) == nil)
    }

    @Test func aCornerGoesToTheSideItIsFurtherPast() {
        #expect(Docking.edge(glass: CGRect(x: 2320, y: -40, width: 260, height: 200), screen: screen) == .bottom)
        #expect(Docking.edge(glass: CGRect(x: 2340, y: -10, width: 260, height: 200), screen: screen) == .right)
    }

    @Test func undockingNeedsAPullOfSixtyPoints() {
        #expect(!Docking.pulledAway(from: .right, by: CGVector(dx: -59, dy: 0)))
        #expect(Docking.pulledAway(from: .right, by: CGVector(dx: -60, dy: 10)))
        #expect(Docking.pulledAway(from: .left, by: CGVector(dx: 80, dy: 0)))
        #expect(Docking.pulledAway(from: .bottom, by: CGVector(dx: 0, dy: 61)))
        #expect(!Docking.pulledAway(from: .bottom, by: CGVector(dx: 200, dy: 0)))
    }
}
