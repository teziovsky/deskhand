import CoreGraphics
import Testing
@testable import DeskhandCore

@Suite struct DragDecisionTests {
    private let screen = CGRect(x: 0, y: 0, width: 1800, height: 1140)

    private func show(_ appearance: DragAppearance, mode: ShelfMode = .floating, ignored: Bool = false,
                      fn: Bool = false, pointer: CGPoint = CGPoint(x: 900, y: 500), strip: CGRect? = nil) -> Bool {
        DragDecision.shouldShow(
            settings: ShelfSettings(mode: mode, appearWhileDragging: appearance), sourceIgnored: ignored, fnHeld: fn,
            pointer: pointer, edgeRegion: strip)
    }

    @Test func dragStartShows() {
        #expect(show(.dragStart))
        #expect(show(.atPointer))
    }

    @Test func neverHidesUnlessFn() {
        #expect(!show(.never))
        #expect(show(.never, fn: true))
    }

    @Test func fnSuppressesADragThatWouldShow() {
        #expect(!show(.dragStart, fn: true))
    }

    @Test func ignoredAppHidesUnlessFn() {
        #expect(!show(.dragStart, ignored: true))
        #expect(show(.dragStart, ignored: true, fn: true))
    }

    @Test func nearEdgeOnlyInTheStrip() {
        let strip = DragDecision.edgeStrip(edge: .right, screen: screen)
        #expect(!show(.nearEdge, mode: .edge, pointer: CGPoint(x: 900, y: 500), strip: strip))
        #expect(show(.nearEdge, mode: .edge, pointer: CGPoint(x: 1799, y: 500), strip: strip))
        // Near the edge, not only at it.
        #expect(show(.nearEdge, mode: .edge, pointer: CGPoint(x: 1745, y: 500), strip: strip))
        #expect(!show(.nearEdge, mode: .edge, pointer: CGPoint(x: 1735, y: 500), strip: strip))
    }

    @Test func edgeStripRightLeftBottom() {
        #expect(DragDecision.edgeStrip(edge: .right, screen: screen) == CGRect(x: 1740, y: 0, width: 60, height: 1140))
        #expect(DragDecision.edgeStrip(edge: .left, screen: screen) == CGRect(x: 0, y: 0, width: 60, height: 1140))
        #expect(DragDecision.edgeStrip(edge: .bottom, screen: screen) == CGRect(x: 0, y: 0, width: 1800, height: 60))
    }

    /// The notch is offered only when the shelf would come for this drag.
    @Test func theNotchFollowsAppearWhileDragging() {
        func offered(_ appearance: DragAppearance, mode: ShelfMode = .floating, ignored: Bool = false,
                     fn: Bool = false) -> Bool {
            var settings = ShelfSettings()
            settings.mode = mode
            settings.appearWhileDragging = appearance
            return DragDecision.notchOffered(settings: settings, sourceIgnored: ignored, fnHeld: fn)
        }
        #expect(offered(.dragStart))
        #expect(offered(.atPointer))
        #expect(offered(.nearEdge, mode: .edge))
        #expect(!offered(.never))
        #expect(offered(.never, fn: true))
        #expect(!offered(.dragStart, ignored: true))
        #expect(offered(.dragStart, ignored: true, fn: true))
        #expect(!offered(.dragStart, fn: true))
    }
}
