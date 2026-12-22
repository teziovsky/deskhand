import Testing
@testable import DeskhandApp

@Suite struct ShortcutGestureTests {
    @Test func pressReleaseToggles() {
        var gesture = ShortcutGesture()
        #expect(gesture.pressed(at: 0) == nil)
        #expect(gesture.released(at: 0.1) == .toggle)
    }

    @Test func holdRestores() {
        var gesture = ShortcutGesture()
        _ = gesture.pressed(at: 0)
        #expect(gesture.tick(at: 0.5) == nil)
        #expect(gesture.tick(at: 1.0) == .restore)
        #expect(gesture.tick(at: 1.5) == nil)
        #expect(gesture.released(at: 2) == nil)
    }

    @Test func holdWithNothingToRestoreDoesNotToggle() {
        var gesture = ShortcutGesture()
        _ = gesture.pressed(at: 0)
        _ = gesture.tick(at: 1.0)
        #expect(gesture.released(at: 1.2) == nil)
        // The next quick press is a plain toggle, not a double press.
        #expect(gesture.pressed(at: 1.3) == nil)
        #expect(gesture.released(at: 1.4) == .toggle)
    }

    @Test func doublePressSavesClipboard() {
        var gesture = ShortcutGesture()
        _ = gesture.pressed(at: 0)
        #expect(gesture.released(at: 0.1) == .toggle)
        #expect(gesture.pressed(at: 0.3) == .saveClipboard)
        #expect(gesture.released(at: 0.4) == nil)
        #expect(gesture.tick(at: 1.5) == nil)
    }

    @Test func slowSecondPressIsAToggle() {
        var gesture = ShortcutGesture()
        _ = gesture.pressed(at: 0)
        _ = gesture.released(at: 0.1)
        #expect(gesture.pressed(at: 0.6) == nil)
        #expect(gesture.released(at: 0.7) == .toggle)
    }

    @Test func thirdQuickPressStartsOver() {
        var gesture = ShortcutGesture()
        _ = gesture.pressed(at: 0)
        _ = gesture.released(at: 0.1)
        _ = gesture.pressed(at: 0.2)
        _ = gesture.released(at: 0.3)
        #expect(gesture.pressed(at: 0.4) == nil)
        #expect(gesture.released(at: 0.5) == .toggle)
    }

    @Test func releaseJustAfterTheHoldTimeIsNotAToggle() {
        var gesture = ShortcutGesture()
        _ = gesture.pressed(at: 0)
        #expect(gesture.released(at: 1.05) == .restore)
    }
}
