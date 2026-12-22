// Adapted from LinearMouse (MIT), Copyright (c) 2021-2026 LinearMouse
import CoreGraphics
import Foundation
import os
import DeskhandCore

/// Session event tap for scroll-wheel events, running on its own thread and run loop.
/// `handle` runs on that thread only (or directly from tests); `start`/`stop` from the main thread.
/// The owner must keep the instance alive while the tap runs (the C callback holds it unretained).
/// The `settings` closure is called on the tap thread for every scroll event: it must be cheap and thread-safe.
nonisolated final class ScrollEventTap {
    private static let log = Logger(subsystem: "com.teziovsky.deskhand", category: "ScrollEventTap")
    private let router: DeviceRouter
    private let settings: @Sendable () -> MouseSettings
    private let setEnabledOverride: ((Bool) -> Void)?

    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?
    private var thread: Thread?

    /// Tap-thread cache: re-resolve only when the device or the profiles change.
    private var cachedDevice: DeviceIdentity?
    private var cachedProfiles: [MouseProfile] = []
    private var cachedScroll = ScrollSettings()

    /// - Parameter setEnabled: test hook; by default re-enables the live tap with `CGEvent.tapEnable`.
    init(router: DeviceRouter, settings: @escaping @Sendable () -> MouseSettings, setEnabled: ((Bool) -> Void)? = nil) {
        self.router = router
        self.settings = settings
        self.setEnabledOverride = setEnabled
    }

    deinit {
        stop()
    }

    /// Creates the tap and starts its thread. Returns false when the tap cannot be created
    /// (usually: Accessibility permission not granted).
    var isRunning: Bool { tap != nil }

    func start() -> Bool {
        guard tap == nil else { return true }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1) << CGEventType.scrollWheel.rawValue,
            callback: scrollEventTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            return false
        }
        self.tap = tap

        let handoff = RunLoopHandoff(source: source)
        let thread = Thread {
            let current = CFRunLoopGetCurrent()
            CFRunLoopAddSource(current, handoff.source, .commonModes)
            handoff.runLoop = current
            handoff.ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Deskhand.ScrollEventTap"
        thread.qualityOfService = .userInteractive
        self.thread = thread
        thread.start()
        handoff.ready.wait()
        runLoop = handoff.runLoop
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    /// Tears the tap down on its own thread (between callbacks, so none is in flight) and waits for it,
    /// at most `timeout`, so quitting cannot hang on a stuck tap thread.
    func stop(timeout: DispatchTimeInterval = .seconds(1)) {
        guard let tap, let runLoop else { return }
        let done = DispatchSemaphore(value: 0)
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            CFRunLoopStop(runLoop)
            done.signal()
        }
        CFRunLoopWakeUp(runLoop)
        if done.wait(timeout: .now() + timeout) == .timedOut {
            Self.log.error("Stopping the scroll event tap timed out; disabling it from the calling thread")
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        self.tap = nil
        self.runLoop = nil
        thread = nil
    }

    func handle(type: CGEventType, event: CGEvent) -> CGEvent? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // Re-enabling on user input too is intentional (plan requirement); LinearMouse only does it on timeout.
            setEnabled(true)
            return event
        case .scrollWheel:
            break
        default:
            return event
        }
        guard event.getIntegerValueField(.eventSourceUserData) != ScrollEventAdapter.syntheticMarker else {
            return event
        }

        let delta = ScrollEventAdapter.read(event)
        let device = router.identity(
            senderID: PrivateHID.shared?.senderID(of: event), isContinuous: delta.isContinuous)
        let result = ScrollTransform.transform(
            delta, settings: scrollSettings(for: device), modifiers: Self.modifiers(event.flags))
        if result.delta != delta {
            ScrollEventAdapter.write(result.delta, to: event)
        }
        // As LinearMouse: the modifier whose action ran is removed, so the app does not apply its own
        // ⌥/⇧ scroll behaviour on top (e.g. a second speed-up in VS Code).
        if let consumed = result.consumedModifier {
            event.flags.remove(Self.flag(for: consumed))
        }
        return event
    }

    private func setEnabled(_ enabled: Bool) {
        if let setEnabledOverride {
            setEnabledOverride(enabled)
        } else if let tap {
            CGEvent.tapEnable(tap: tap, enable: enabled)
        }
    }

    private func scrollSettings(for device: DeviceIdentity) -> ScrollSettings {
        let profiles = settings().profiles
        // Array == short-circuits on a shared buffer, so an unchanged snapshot costs a pointer compare.
        if device != cachedDevice || profiles != cachedProfiles {
            cachedScroll = ProfileResolver.resolve(for: device, profiles: profiles).scroll
            cachedDevice = device
            cachedProfiles = profiles
        }
        return cachedScroll
    }

    private static func modifiers(_ flags: CGEventFlags) -> Set<ModifierKey> {
        Set(ModifierKey.allCases.filter { flags.contains(flag(for: $0)) })
    }

    private static func flag(for key: ModifierKey) -> CGEventFlags {
        switch key {
        case .option: .maskAlternate
        case .shift: .maskShift
        case .control: .maskControl
        case .command: .maskCommand
        }
    }
}

/// Passes the run loop source in and the thread's run loop out; `ready` orders the two.
nonisolated final class RunLoopHandoff: @unchecked Sendable {
    let source: CFRunLoopSource
    let ready = DispatchSemaphore(value: 0)
    var runLoop: CFRunLoop?

    init(source: CFRunLoopSource) {
        self.source = source
    }
}

nonisolated private func scrollEventTapCallback(
    proxy _: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<ScrollEventTap>.fromOpaque(refcon).takeUnretainedValue()
    return tap.handle(type: type, event: event).map { Unmanaged.passUnretained($0) }
}
