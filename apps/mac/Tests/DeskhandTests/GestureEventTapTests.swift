import ApplicationServices
import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class GestureEventTapTests {
    private let trackpad = DeviceIdentity(category: .trackpad, vendorID: 0x5AC, productID: 0x324, name: "Built-in")
    private var fired: [(SwipeGesture, GestureAction)] = []

    private func makeTap(gestures: [SwipeGesture: GestureAction], match: DeviceMatch? = nil) -> GestureEventTap {
        var profile = MouseProfile(
            name: "Built-in", match: match ?? DeviceMatch(category: .trackpad, vendorID: 0x5AC, productID: 0x324))
        profile.gestures = gestures
        let settings = MouseSettings(profiles: [profile])
        let router = DeviceRouter()
        router.update(devices: [7: trackpad])
        return GestureEventTap(
            router: router, settings: { settings }, fire: { [unowned self] in fired.append(($0, $1)) })
    }

    private func three(_ x: Double) -> [TouchPoint] {
        [TouchPoint(x: x - 0.05, y: 0.5), TouchPoint(x: x, y: 0.5), TouchPoint(x: x + 0.05, y: 0.5)]
    }

    @Test func handleFiresConfiguredActionForDevice() {
        let left = SwipeGesture(fingers: 3, direction: .left)
        let tap = makeTap(gestures: [left: .shell(command: "x")])
        tap.handle(touches: three(0.5), senderID: 7)
        tap.handle(touches: three(0.38), senderID: 7)
        #expect(fired.count == 1)
        #expect(fired.first?.0 == left)
        #expect(fired.first?.1 == .shell(command: "x"))
    }

    @Test func systemActionNeverFires() {
        let tap = makeTap(gestures: [SwipeGesture(fingers: 3, direction: .left): .system])
        tap.handle(touches: three(0.5), senderID: 7)
        tap.handle(touches: three(0.38), senderID: 7)
        #expect(fired.isEmpty)
    }

    @Test func unknownSenderUsesLastTrackpad() {
        let tap = makeTap(gestures: [SwipeGesture(fingers: 3, direction: .right): .shell(command: "y")])
        tap.handle(touches: [TouchPoint(x: 0.5, y: 0.5)], senderID: 7)
        tap.handle(touches: three(0.5), senderID: nil)
        tap.handle(touches: three(0.62), senderID: nil)
        #expect(fired.map(\.1) == [.shell(command: "y")])
    }

    /// The resolved settings are kept between frames, but a change of the profiles must still count.
    @Test func changedProfilesTakeEffectOnTheNextSwipe() {
        var profile = MouseProfile(name: "Built-in", match: DeviceMatch(category: .trackpad))
        profile.gestures = [SwipeGesture(fingers: 3, direction: .right): .shell(command: "one")]
        var settings = MouseSettings(profiles: [profile])
        let router = DeviceRouter()
        router.update(devices: [7: trackpad])
        let tap = GestureEventTap(
            router: router, settings: { settings }, fire: { [unowned self] in fired.append(($0, $1)) })
        func swipe() {
            tap.handle(touches: three(0.2), senderID: 7)
            tap.handle(touches: three(0.6), senderID: 7)
            tap.handle(touches: [], senderID: 7)
        }
        swipe()
        profile.gestures = [SwipeGesture(fingers: 3, direction: .right): .shell(command: "two")]
        settings = MouseSettings(profiles: [profile])
        swipe()
        #expect(fired.map(\.1) == [.shell(command: "one"), .shell(command: "two")])
    }

    /// A listen-only tap needs Input Monitoring, which the app never asks for: swipes then work only while one
    /// of the app's own windows is in front.
    @Test func tapNeedsNoInputMonitoring() {
        #expect(GestureEventTap.options == .defaultTap)
    }

    /// The live tap, as the app runs it: its callback is on another thread, and one isolated to the main actor
    /// crashes the app at the first touch of the trackpad. Needs Accessibility for the process running the tests.
    @Test(.enabled(if: AXIsProcessTrusted())) func liveTapHandlesAFrame() async throws {
        let router = DeviceRouter()
        router.update(devices: [7: trackpad])
        _ = router.identity(senderID: 7, isContinuous: true)
        var frames = 0
        let tap = GestureEventTap(
            router: router,
            settings: {
                frames += 1
                return MouseSettings(profiles: [])
            }, fire: { _, _ in })
        #expect(tap.start())
        defer { tap.stop() }
        let event = try #require(CGEvent(source: nil))
        event.type = try #require(CGEventType(rawValue: 29))
        for _ in 0..<50 where frames == 0 {
            event.post(tap: .cgSessionEventTap)
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(frames > 0, "the frame went from the tap's thread to the main thread")
    }
}
