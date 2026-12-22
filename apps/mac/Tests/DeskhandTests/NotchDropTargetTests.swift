import AppKit
import Testing
@testable import DeskhandApp

@MainActor @Suite struct NotchDropTargetTests {
    @Test func dropTargetAcceptsAndRegistersTypes() {
        var received = 0
        let view = NotchDropView(notch: CGRect(x: 40, y: 36, width: 204, height: 32)) { _ in
            received += 1
            return true
        }
        #expect(view.registeredDraggedTypes.contains(.fileURL))
        let pasteboard = NSPasteboard(name: .init("NotchDropTargetTests-\(UUID().uuidString)"))
        #expect(view.accept(pasteboard))
        #expect(received == 1)
    }

    @Test func onlyTheNotchTakesDrops() {
        let view = NotchDropView(notch: CGRect(x: 40, y: 36, width: 204, height: 32)) { _ in true }
        #expect(view.isOverNotch(CGPoint(x: 140, y: 50)))
        #expect(view.isOverNotch(CGPoint(x: 140, y: 28)))   // the glow below it
        #expect(!view.isOverNotch(CGPoint(x: 5, y: 50)))
        #expect(!view.isOverNotch(CGPoint(x: 140, y: 5)))
    }
}
