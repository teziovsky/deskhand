import CoreGraphics
import Testing
@testable import DeskhandCore

@Suite struct FloatingPlacementTests {
    private let laptop = CGRect(x: 0, y: 0, width: 1800, height: 1140)
    private let external = CGRect(x: 1800, y: 0, width: 2560, height: 1415)

    @Test func arrangementKeyIgnoresOrder() {
        #expect(FloatingPlacement.arrangementKey([laptop, external])
            == FloatingPlacement.arrangementKey([external, laptop]))
        #expect(FloatingPlacement.arrangementKey([laptop]) == "0,0,1800,1140")
        #expect(FloatingPlacement.arrangementKey([laptop, external]) == "0,0,1800,1140|1800,0,2560,1415")
    }

    @Test func keepsFrameFullyOnScreen() {
        let frame = CGRect(x: 1400, y: 100, width: 320, height: 300)
        #expect(FloatingPlacement.clamp(frame, to: [laptop], main: laptop) == frame)
    }

    @Test func pullsMostlyOnScreenFrameFullyInside() {
        let frame = CGRect(x: 1600, y: 100, width: 320, height: 300)  // 200 of 320 wide on the laptop
        #expect(FloatingPlacement.clamp(frame, to: [laptop], main: laptop) == CGRect(x: 1480, y: 100, width: 320,
            height: 300))
    }

    @Test func grownPanelBelowTheScreenMovesUp() {
        let frame = CGRect(x: 100, y: -200, width: 320, height: 500)
        #expect(FloatingPlacement.clamp(frame, to: [laptop], main: laptop) == CGRect(x: 100, y: 0, width: 320,
            height: 500))
    }

    @Test func pullsPartlyOffscreenFrameInside() {
        let frame = CGRect(x: 1700, y: 100, width: 320, height: 300)
        let clamped = FloatingPlacement.clamp(frame, to: [laptop], main: laptop)
        #expect(clamped == CGRect(x: 1480, y: 100, width: 320, height: 300))
    }

    @Test func clampsOntoVisibleScreen() {
        let onRemovedExternal = CGRect(x: 2500, y: 500, width: 320, height: 300)
        let clamped = FloatingPlacement.clamp(onRemovedExternal, to: [laptop], main: laptop)
        #expect(clamped == FloatingPlacement.defaultFrame(size: onRemovedExternal.size, main: laptop))
        #expect(laptop.contains(clamped))
    }

    @Test func defaultIsTopRight() {
        let frame = FloatingPlacement.defaultFrame(size: CGSize(width: 320, height: 300), main: laptop)
        #expect(frame == CGRect(x: 1800 - 20 - 320, y: 1140 - 20 - 300, width: 320, height: 300))
    }

    // Empty, the shelf opens by the pointer; with files it goes to a corner.

    @Test func cornersSitTwentyPointsInFromTheVisibleArea() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1410)
        let size = CGSize(width: 360, height: 300)
        #expect(FloatingPlacement.cornerFrame(size: size, position: .topRight, screen: screen)
            == CGRect(x: 2180, y: 1090, width: 360, height: 300))
        #expect(FloatingPlacement.cornerFrame(size: size, position: .topLeft, screen: screen)
            == CGRect(x: 20, y: 1090, width: 360, height: 300))
        #expect(FloatingPlacement.cornerFrame(size: size, position: .bottomRight, screen: screen)
            == CGRect(x: 2180, y: 20, width: 360, height: 300))
        #expect(FloatingPlacement.cornerFrame(size: size, position: .bottomLeft, screen: screen)
            == CGRect(x: 20, y: 20, width: 360, height: 300))
    }

    @Test func nearThePointerItsTopLeftIsJustBelowRightOfIt() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1410)
        let frame = FloatingPlacement.nearPointer(
            CGPoint(x: 1000, y: 800), size: CGSize(width: 360, height: 200), screens: [screen], main: screen)
        // The glass (20 pt inside the frame) starts 24 pt right of and below the pointer.
        #expect(frame.minX + 20 == 1024)
        #expect(frame.maxY - 20 == 776)
    }

    @Test func nearThePointerStaysOnItsScreen() {
        let left = CGRect(x: 0, y: 0, width: 2560, height: 1410)
        let right = CGRect(x: 2560, y: 0, width: 2560, height: 1440)
        let frame = FloatingPlacement.nearPointer(
            CGPoint(x: 2550, y: 30), size: CGSize(width: 360, height: 200), screens: [left, right], main: left)
        #expect(left.contains(frame))
    }

    /// The shelf follows the pointer to another screen, keeping its place on it.
    @Test func aFrameMovedToAnotherScreenKeepsItsPlaceFromTheTopLeft() {
        let left = CGRect(x: 0, y: 0, width: 2560, height: 1410)
        let right = CGRect(x: 2560, y: -200, width: 1920, height: 1050)
        let frame = CGRect(x: 300, y: 900, width: 360, height: 240)
        #expect(FloatingPlacement.moved(frame, from: left, to: right) == CGRect(x: 2860, y: 340, width: 360,
            height: 240))
        // Too far for the smaller screen: kept on it.
        let far = CGRect(x: 2100, y: 100, width: 360, height: 240)
        #expect(right.contains(FloatingPlacement.moved(far, from: left, to: right)))
    }
}
