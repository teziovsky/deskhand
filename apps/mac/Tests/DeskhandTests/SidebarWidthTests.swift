import AppKit
import Testing
@testable import DeskhandApp

@MainActor @Suite struct SidebarWidthTests {
    /// SwiftUI ignores `navigationSplitViewColumnWidth` in a hand-made window (the sidebar stays at its 140 pt
    /// minimum), so the split view controller under the hosting view is set directly.
    @Test func setsTheSidebarItemAndPosition() throws {
        let split = NSSplitViewController()
        split.addSplitViewItem(NSSplitViewItem(sidebarWithViewController: NSViewController()))
        split.splitViewItems[0].viewController.view = NSView()
        split.addSplitViewItem(NSSplitViewItem(viewController: NSViewController()))
        split.splitViewItems[1].viewController.view = NSView()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 640), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.contentViewController = split
        // As in the app: the window is laid out at its size before the width is set.
        window.setContentSize(NSSize(width: 900, height: 640))
        split.view.layoutSubtreeIfNeeded()

        #expect(SidebarWidth.apply(in: try #require(window.contentView), min: 220, ideal: 245, max: 300))
        split.view.layoutSubtreeIfNeeded()
        #expect(split.splitViewItems[0].minimumThickness == 220)
        #expect(split.splitViewItems[0].maximumThickness == 300)
        #expect(abs(split.splitViewItems[0].viewController.view.frame.width - 245) < 1)
    }

    @Test func noSplitViewFound() {
        #expect(!SidebarWidth.apply(in: NSView(), min: 220, ideal: 245, max: 300))
    }
}
