// Adapted from LinearMouse (MIT), Copyright (c) 2021-2026 LinearMouse
import Foundation
import IOKit.hidsystem
import DeskhandCore

/// One IOHID service's pointer properties. Originals are read once, before any write;
/// `restore` writes back only the properties this target changed.
final class HIDPointerTarget: PointerTarget {
    private enum Key {
        static let linearScaling = "HIDUseLinearScalingMouseAcceleration"
        static let resolution = "HIDPointerResolution"
        static let accelerationType = "HIDPointerAccelerationType"
        static let mouseAcceleration = "HIDMouseAcceleration"
    }

    /// LinearMouse's fallbacks when a device reports no value.
    private static let fallbackResolution = 400.0
    private static let fallbackAcceleration = 0.6875

    let original: (acceleration: Double?, resolution: Double?, linearScaling: Int?)
    private let service: IOHIDServiceClient
    private let hid: PrivateHID.Symbols
    private let accelerationKey: String
    private var touched: Set<String> = []

    init(service: IOHIDServiceClient, hid: PrivateHID.Symbols) {
        self.service = service
        self.hid = hid
        let copy = { (key: String) in hid.serviceClientCopyProperty(service, key as CFString)?.takeRetainedValue() }
        accelerationKey = copy(Key.accelerationType) as? String ?? Key.mouseAcceleration
        original = (
            acceleration: (copy(accelerationKey) as? NSNumber).map { Self.fromFixed($0.intValue) },
            resolution: (copy(Key.resolution) as? NSNumber).map { Self.fromFixed($0.intValue) },
            linearScaling: (copy(Key.linearScaling) as? NSNumber)?.intValue
        )
    }

    /// Without `HIDUseLinearScalingMouseAcceleration` (pre-Sonoma), acceleration -1 disables it instead.
    func setLinearScaling(_ enabled: Bool) -> Bool {
        if original.linearScaling != nil {
            return write(enabled ? 1 : 0, forKey: Key.linearScaling)
        }
        if enabled { return setAcceleration(-1) }
        return setAcceleration(original.acceleration ?? Self.fallbackAcceleration)
    }

    /// Re-writes the current acceleration afterwards so the new resolution takes effect.
    func setResolution(_ resolution: Double) -> Bool {
        let clamped = min(max(resolution, PointerMath.resolutionRange.lowerBound),
            PointerMath.resolutionRange.upperBound)
        guard write(Self.toFixed(clamped), forKey: Key.resolution) else { return false }
        guard let current = currentFixed(accelerationKey) else { return true }
        return write(current, forKey: accelerationKey)
    }

    func setAcceleration(_ acceleration: Double) -> Bool {
        let value = acceleration == -1 ? -1 : min(max(acceleration, 0), 40)
        return write(Self.toFixed(value), forKey: accelerationKey)
    }

    /// Same order as LinearMouse: speed, acceleration, then linear scaling.
    func restore() -> Bool {
        var succeeded = true
        if touched.contains(Key.resolution) {
            let value = Self.toFixed(original.resolution ?? Self.fallbackResolution)
            succeeded = write(value, forKey: Key.resolution) && succeeded
        }
        if touched.contains(accelerationKey) {
            let value = Self.toFixed(original.acceleration ?? Self.fallbackAcceleration)
            succeeded = write(value, forKey: accelerationKey) && succeeded
        }
        if touched.contains(Key.linearScaling), let value = original.linearScaling {
            succeeded = write(value, forKey: Key.linearScaling) && succeeded
        }
        if succeeded { touched.removeAll() }
        return succeeded
    }

    private func currentFixed(_ key: String) -> Int? {
        (hid.serviceClientCopyProperty(service, key as CFString)?.takeRetainedValue() as? NSNumber)?.intValue
    }

    private func write(_ value: Int, forKey key: String) -> Bool {
        touched.insert(key)
        return hid.serviceClientSetProperty(service, key as CFString, value as CFNumber).boolValue
    }

    static func toFixed(_ value: Double) -> Int { Int(value * 65536) }
    static func fromFixed(_ value: Int) -> Double { Double(value) / 65536 }
}
