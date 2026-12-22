import CoreGraphics
import Testing
@testable import DeskhandCore

@Suite struct EdgePlacementTests {
    private let screen = CGRect(x: 0, y: 0, width: 1800, height: 1140)
    private let column = CGSize(width: 152, height: 500)
    private let row = CGSize(width: 600, height: 180)

    @Test func edgeFramesRight() {
        let frames = EdgePlacement.frames(edge: .right, size: column, screen: screen)
        #expect(frames.shown == CGRect(x: 1648, y: 320, width: 152, height: 500))
        #expect(frames.hidden.minX >= screen.maxX)
        #expect(frames.hidden.minY == frames.shown.minY)
    }

    @Test func edgeFramesLeft() {
        let frames = EdgePlacement.frames(edge: .left, size: column, screen: screen)
        #expect(frames.shown == CGRect(x: 0, y: 320, width: 152, height: 500))
        #expect(frames.hidden.maxX <= screen.minX)
    }

    @Test func edgeFramesBottom() {
        let frames = EdgePlacement.frames(edge: .bottom, size: row, screen: screen)
        #expect(frames.shown == CGRect(x: 600, y: 0, width: 600, height: 180))
        #expect(frames.hidden.maxY <= screen.minY)
        #expect(frames.hidden.minX == frames.shown.minX)
    }

    @Test func edgeFramesFollowTheScreen() {
        let external = CGRect(x: 1800, y: 0, width: 2560, height: 1415)
        let frames = EdgePlacement.frames(edge: .right, size: column, screen: external)
        #expect(external.contains(frames.shown))
        #expect(frames.shown.maxX == external.maxX)
    }

    @Test func columnTallerThanScreenIsCut() {
        let frames = EdgePlacement.frames(edge: .right, size: CGSize(width: 152, height: 2000), screen: screen)
        #expect(frames.shown.height == screen.height)
        #expect(frames.shown.minY == screen.minY)
    }
}
