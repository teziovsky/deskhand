import os
import DeskhandCore

/// Maps an event's IOHID sender to a device. Updated from the main thread, queried from the tap thread.
nonisolated final class DeviceRouter: Sendable {
    static let anyMouse = DeviceIdentity(category: .mouse, vendorID: 0, productID: 0, name: "Any mouse")
    static let anyTrackpad = DeviceIdentity(category: .trackpad, vendorID: 0, productID: 0, name: "Trackpad")

    private struct State {
        var devices: [UInt64: DeviceIdentity] = [:]
        /// Last device seen per event continuity; `lastContinuous` never holds a mouse, so continuous
        /// events from unknown senders never inherit a mouse profile.
        var lastDiscrete: DeviceIdentity?
        var lastContinuous: DeviceIdentity?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func update(devices: [UInt64: DeviceIdentity]) {
        state.withLock { state in
            state.devices = devices
            let present = Set(devices.values)
            if let last = state.lastDiscrete, !present.contains(last) { state.lastDiscrete = nil }
            if let last = state.lastContinuous, !present.contains(last) { state.lastContinuous = nil }
        }
    }

    /// Known sender → its device; otherwise the last device seen with the same continuity;
    /// otherwise the synthetic "Any mouse" / "Trackpad".
    func identity(senderID: UInt64?, isContinuous: Bool) -> DeviceIdentity {
        state.withLock { state in
            if let senderID, let device = state.devices[senderID] {
                if !isContinuous {
                    state.lastDiscrete = device
                } else if device.category != .mouse {
                    // A mouse sending continuous events must not hand its profile to unknown (trackpad) senders.
                    state.lastContinuous = device
                }
                return device
            }
            if isContinuous { return state.lastContinuous ?? Self.anyTrackpad }
            return state.lastDiscrete ?? Self.anyMouse
        }
    }
}
