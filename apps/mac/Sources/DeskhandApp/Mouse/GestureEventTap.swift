import AppKit
import os
import DeskhandCore

/// Watches trackpad gesture events (never changes them) and turns the touches into swipes with
/// `SwipeRecognizer`, one per device. The tap runs on its own thread, so a busy main thread never delays
/// gestures in other apps; it only copies each event, and the main thread does the rest.
final class GestureEventTap {
    private static let log = Logger(subsystem: "com.teziovsky.deskhand", category: "Gestures")
    /// `NSEvent.EventType.gesture`; CGEventType has no case for it.
    nonisolated private static let gestureType: UInt32 = 29
    /// Not `.listenOnly`: that needs Input Monitoring, which the app does not ask for. Without it macOS keeps
    /// switching the tap off and only this app's own windows still deliver gestures.
    nonisolated static let options = CGEventTapOptions.defaultTap

    private let router: DeviceRouter
    private let settings: () -> MouseSettings
    private let fire: (SwipeGesture, GestureAction) -> Void
    private var recognizers: [DeviceIdentity: SwipeRecognizer] = [:]
    /// Every trackpad frame asks for the device's settings: resolved again only when the device or the
    /// profiles change (as the scroll tap does).
    private var cachedDevice: DeviceIdentity?
    private var cachedProfiles: [MouseProfile] = []
    private var cachedResolved = ResolvedMouseSettings()
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?

    /// - Parameter fire: called on the main thread for a recognized swipe whose action is not macOS's.
    init(
        router: DeviceRouter, settings: @escaping () -> MouseSettings,
        fire: @escaping (SwipeGesture, GestureAction) -> Void
    ) {
        self.router = router
        self.settings = settings
        self.fire = fire
    }

    isolated deinit {
        stop()
    }

    var isRunning: Bool { tap != nil }

    /// False when the tap cannot be created (no Accessibility permission).
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .tailAppendEventTap, options: Self.options,
            eventsOfInterest: CGEventMask(1) << Self.gestureType,
            callback: Self.callback, userInfo: nil
        ) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            return false
        }
        Self.active = self
        self.tap = tap
        let handoff = RunLoopHandoff(source: source)
        let thread = Thread {
            let current = CFRunLoopGetCurrent()
            CFRunLoopAddSource(current, handoff.source, .commonModes)
            handoff.runLoop = current
            handoff.ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Deskhand.GestureEventTap"
        thread.qualityOfService = .userInteractive
        thread.start()
        handoff.ready.wait()
        runLoop = handoff.runLoop
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        // The callback holds no state of this object, so a frame in flight needs no waiting for.
        CFMachPortInvalidate(tap)
        if let runLoop { CFRunLoopStop(runLoop) }
        self.tap = nil
        runLoop = nil
        recognizers = [:]
        cachedDevice = nil
        cachedProfiles = []
    }

    /// The running tap's owner, for the C callback.
    private static weak var active: GestureEventTap?

    /// Nonisolated: a closure isolated to the main actor crashes when the tap thread calls it.
    nonisolated static let callback: CGEventTapCallBack = { _, type, event, _ in GestureEventTap.handle(type, event) }

    /// Runs on the tap's thread. The touches must be read on the main thread: elsewhere `allTouches()` is
    /// always empty.
    private nonisolated static func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            DispatchQueue.main.async {
                if let tap = active?.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            }
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == gestureType, let copy = event.copy() else {
            return Unmanaged.passUnretained(event)
        }
        let sender = PrivateHID.shared?.senderID(of: event)
        // Only the main thread touches the copy from here on.
        nonisolated(unsafe) let frame = copy
        DispatchQueue.main.async {
            // Frames still queued when the tap stopped are dropped.
            guard let active, active.isRunning else { return }
            active.handle(touches: touches(in: frame), senderID: sender)
        }
        return Unmanaged.passUnretained(event)
    }

    private static func touches(in event: CGEvent) -> [TouchPoint] {
        guard let event = NSEvent(cgEvent: event) else { return [] }
        return event.allTouches()
            .filter { [.began, .moved, .stationary].contains($0.phase) }
            .map { TouchPoint(x: Double($0.normalizedPosition.x), y: Double($0.normalizedPosition.y)) }
    }

    /// One trackpad frame. Unknown senders count as the last trackpad seen (`DeviceRouter`).
    func handle(touches: [TouchPoint], senderID: UInt64?) {
        let device = router.identity(senderID: senderID, isContinuous: true)
        guard device.category == .trackpad else { return }
        let resolved = resolvedSettings(for: device)
        var recognizer = recognizers[device] ?? SwipeRecognizer()
        let gesture = recognizer.feed(touches: touches, distance: resolved.swipeDistance)
        recognizers[device] = recognizer
        guard let gesture, let action = resolved.gestures[gesture], action != .system else { return }
        Self.log.info("Swipe \(gesture.key, privacy: .public) on \(device.name, privacy: .public)")
        fire(gesture, action)
    }

    private func resolvedSettings(for device: DeviceIdentity) -> ResolvedMouseSettings {
        let profiles = settings().profiles
        // Array == short-circuits on a shared buffer, so an unchanged snapshot costs a pointer compare.
        if device != cachedDevice || profiles != cachedProfiles {
            cachedResolved = ProfileResolver.resolve(for: device, profiles: profiles)
            cachedDevice = device
            cachedProfiles = profiles
        }
        return cachedResolved
    }
}
