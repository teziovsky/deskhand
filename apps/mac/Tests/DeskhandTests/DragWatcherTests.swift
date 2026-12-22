import AppKit
import Testing
@testable import DeskhandApp

@MainActor @Suite final class DragWatcherTests {
    private var changeCount = 0
    private var types: [NSPasteboard.PasteboardType] = [.fileURL]
    private var frontmost: String? = "com.apple.finder"
    private var windowOwner: String?
    private var windowLookups: [CGPoint] = []
    private var started: [DragInfo] = []
    private var moves: [(CGPoint, Bool)] = []
    private var ends = 0

    private func makeWatcher() -> DragWatcher {
        let watcher = DragWatcher(
            changeCount: { [unowned self] in changeCount },
            types: { [unowned self] in types },
            windowOwner: { [unowned self] in
                windowLookups.append($0)
                return windowOwner
            },
            frontmost: { [unowned self] in frontmost },
            ownBundleID: "com.teziovsky.deskhand")
        watcher.onStart = { [unowned self] in started.append($0) }
        watcher.onMove = { [unowned self] in moves.append(($0, $1)) }
        watcher.onEnd = { [unowned self] in ends += 1 }
        return watcher
    }

    @Test func fileDragStarts() {
        let watcher = makeWatcher()
        watcher.handle(.down(CGPoint(x: 1, y: 1)))
        changeCount += 1
        watcher.handle(.dragged(CGPoint(x: 5, y: 5), fn: false))
        #expect(started.count == 1)
        #expect(started.first?.sourceBundleID == "com.apple.finder")
        #expect(started.first?.pointer == CGPoint(x: 5, y: 5))
        watcher.handle(.dragged(CGPoint(x: 9, y: 9), fn: false))
        #expect(started.count == 1)
        #expect(moves.last?.0 == CGPoint(x: 9, y: 9))
    }

    @Test func mouseMoveWithoutDragPasteboardChangeIsIgnored() {
        let watcher = makeWatcher()
        watcher.handle(.down(.zero))
        watcher.handle(.dragged(CGPoint(x: 50, y: 50), fn: false))
        watcher.handle(.up)
        #expect(started.isEmpty)
        #expect(moves.isEmpty)
        #expect(ends == 0)
    }

    @Test func unsupportedTypesAreIgnored() {
        types = [NSPasteboard.PasteboardType("com.example.private")]
        let watcher = makeWatcher()
        watcher.handle(.down(.zero))
        changeCount += 1
        watcher.handle(.dragged(CGPoint(x: 5, y: 5), fn: false))
        #expect(started.isEmpty)
    }

    @Test func dragFromThisAppIsIgnored() {
        frontmost = "com.teziovsky.deskhand"
        let watcher = makeWatcher()
        watcher.handle(.down(.zero))
        changeCount += 1
        watcher.handle(.dragged(CGPoint(x: 5, y: 5), fn: false))
        watcher.handle(.up)
        #expect(started.isEmpty)
        #expect(ends == 0)
    }

    @Test func endFiresOnceAfterAStartedDrag() {
        let watcher = makeWatcher()
        watcher.handle(.down(.zero))
        changeCount += 1
        watcher.handle(.dragged(CGPoint(x: 5, y: 5), fn: false))
        watcher.handle(.up)
        watcher.handle(.up)
        #expect(ends == 1)
    }

    @Test func fnIsReportedWhileMoving() {
        let watcher = makeWatcher()
        watcher.handle(.down(.zero))
        changeCount += 1
        watcher.handle(.dragged(CGPoint(x: 5, y: 5), fn: true))
        #expect(started.first?.fn == true)
        watcher.handle(.dragged(CGPoint(x: 6, y: 6), fn: false))
        #expect(moves.last?.1 == false)
    }

    @Test func aMissedMouseUpEndsTheDragAtTheNextDown() {
        let watcher = makeWatcher()
        watcher.handle(.down(.zero))
        changeCount += 1
        watcher.handle(.dragged(CGPoint(x: 5, y: 5), fn: false))
        watcher.handle(.down(.zero))
        #expect(ends == 1)
    }

    @Test func sourceIsTakenAtMouseDown() {
        let watcher = makeWatcher()
        watcher.handle(.down(.zero))
        frontmost = "com.example.later"
        changeCount += 1
        watcher.handle(.dragged(CGPoint(x: 5, y: 5), fn: false))
        #expect(started.first?.sourceBundleID == "com.apple.finder")
    }

    /// Listing every window on screen is for drags, not for every click; it looks where the button went down.
    @Test func theWindowUnderTheMouseDownIsLookedUpOnlyOnceADragStarts() {
        let watcher = makeWatcher()
        windowOwner = "com.apple.Safari"
        watcher.handle(.down(CGPoint(x: 10, y: 20)))
        watcher.handle(.dragged(CGPoint(x: 12, y: 22), fn: false))
        watcher.handle(.up)
        #expect(windowLookups.isEmpty)

        watcher.handle(.down(CGPoint(x: 30, y: 40)))
        changeCount += 1
        watcher.handle(.dragged(CGPoint(x: 90, y: 90), fn: false))
        watcher.handle(.dragged(CGPoint(x: 95, y: 95), fn: false))
        #expect(windowLookups == [CGPoint(x: 30, y: 40)])
        #expect(started.first?.sourceBundleID == "com.apple.Safari")
    }

    /// Safari (WebKit) clears the drag pasteboard first and fills it a moment later.
    @Test func aDragWhoseTypesComeLateStillStarts() {
        let watcher = makeWatcher()
        watcher.handle(.down(.zero))
        changeCount += 1
        types = []
        watcher.handle(.dragged(CGPoint(x: 5, y: 5), fn: false))
        #expect(started.isEmpty)
        types = [.URL, NSPasteboard.PasteboardType("com.apple.pasteboard.promised-file-url")]
        watcher.handle(.dragged(CGPoint(x: 8, y: 8), fn: false))
        #expect(started.count == 1)
    }

    /// From Safari and Mail the shelf did not come. WebKit starts its drag late and no
    /// more mouse events reach the monitor then; while the button is down the watcher looks by itself.
    @Test func aDragWithoutFurtherMouseEventsStartsFromPolling() {
        let watcher = makeWatcher()
        watcher.handle(.down(.zero))
        watcher.handle(.dragged(CGPoint(x: 2, y: 2), fn: false))
        #expect(started.isEmpty)
        changeCount += 1
        watcher.poll(pointer: CGPoint(x: 40, y: 40), fn: false, buttonDown: true)
        #expect(started.first?.pointer == CGPoint(x: 40, y: 40))
        watcher.poll(pointer: CGPoint(x: 60, y: 40), fn: true, buttonDown: true)
        #expect(moves.last?.0 == CGPoint(x: 60, y: 40))
        #expect(moves.last?.1 == true)
        // The mouse-up never came either: a released button ends the drag.
        watcher.poll(pointer: CGPoint(x: 60, y: 40), fn: false, buttonDown: false)
        #expect(ends == 1)
    }
}
