import Foundation
import Testing
@testable import DeskhandApp

/// Accessibility calls into this app's own windows run AppKit on the calling thread; off the main thread
/// that crashed the app ("Must only be used from the main thread") when ⌘⇥ chose the settings window.
@Suite struct AXWindowsOwnProcessTests {
    @Test func ownWindowsAreNotReadOffTheMainThread() async {
        let pid = ProcessInfo.processInfo.processIdentifier
        let reachable = await Task.detached { AXWindows.isReachable(pid: pid) }.value
        #expect(!reachable)
        let found = await Task.detached { AXWindows.bringForward(pid: pid, id: 1) }.value
        #expect(!found)
        #expect(await Task.detached { AXWindows.isReachable(pid: 1) }.value)
    }

    @MainActor @Test func ownWindowsAreReadOnTheMainThread() {
        #expect(AXWindows.isReachable(pid: ProcessInfo.processInfo.processIdentifier))
    }
}
