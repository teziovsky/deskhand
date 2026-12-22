import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite struct SystemGesturesTests {
    private func gestures(_ values: [String: Int]) -> SystemGestures {
        SystemGestures { domain, key in values["\(domain)/\(key)"] ?? values[key] }
    }

    private func swipe(_ fingers: Int, _ direction: SwipeGesture.Direction) -> SwipeGesture {
        SwipeGesture(fingers: fingers, direction: direction)
    }

    @Test func defaultsWithNoKeys() {
        let system = gestures([:])
        #expect(system.systemUse(of: swipe(4, .left)) == .switchSpaces)
        #expect(system.systemUse(of: swipe(4, .up)) == .missionControl)
        // macOS ships with App Exposé off.
        #expect(system.systemUse(of: swipe(4, .down)) == nil)
        #expect(system.systemUse(of: swipe(3, .left)) == nil)
        #expect(system.systemUse(of: swipe(3, .up)) == nil)
    }

    @Test func threeFingerHorizontalOnMeansSpaces() {
        #expect(gestures(["TrackpadThreeFingerHorizSwipeGesture": 2]).systemUse(of: swipe(3, .right)) == .switchSpaces)
        #expect(gestures(["TrackpadThreeFingerHorizSwipeGesture": 1]).systemUse(of: swipe(3, .right)) == .swipePages)
    }

    @Test func eitherTrackpadDomainTurnsItOn() {
        let system = gestures([
            "com.apple.driver.AppleBluetoothMultitouch.trackpad/TrackpadThreeFingerVertSwipeGesture": 2,
            "com.apple.AppleMultitouchTrackpad/TrackpadThreeFingerVertSwipeGesture": 0
        ])
        #expect(system.systemUse(of: swipe(3, .up)) == .missionControl)
    }

    @Test func missionControlOffInDock() {
        let system = gestures([
            "com.apple.dock/showMissionControlGestureEnabled": 0, "com.apple.dock/showAppExposeGestureEnabled": 1
        ])
        #expect(system.systemUse(of: swipe(4, .up)) == nil)
        #expect(system.systemUse(of: swipe(4, .down)) == .appExpose)
    }

    @Test func fourFingerHorizontalOff() {
        #expect(gestures(["TrackpadFourFingerHorizSwipeGesture": 0]).systemUse(of: swipe(4, .left)) == nil)
    }
}
