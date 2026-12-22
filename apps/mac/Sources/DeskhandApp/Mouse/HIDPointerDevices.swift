// Adapted from LinearMouse (MIT), Copyright (c) 2021-2026 LinearMouse
import Foundation
import IOKit.hidsystem
import os
import DeskhandCore

/// Tracks pointer devices (Generic Desktop mouse/pointer services), publishes them keyed by
/// registry ID (= IOHIDEvent sender ID) to the router, and applies resolved pointer settings on connect.
/// Main thread only: the event system client is scheduled on the main queue.
final class HIDPointerDevices {
    private(set) var devices: [UInt64: DeviceIdentity] = [:] {
        didSet { onDevicesChange(Array(devices.values)) }
    }
    /// Runs whenever a device connects or disconnects, with the connected devices.
    var onDevicesChange: ([DeviceIdentity]) -> Void = { _ in }

    private static let log = Logger(subsystem: "com.teziovsky.deskhand", category: "HIDPointerDevices")
    private static let matching = [
        ["DeviceUsagePage": kHIDPage_GenericDesktop, "DeviceUsage": kHIDUsage_GD_Mouse],
        ["DeviceUsagePage": kHIDPage_GenericDesktop, "DeviceUsage": kHIDUsage_GD_Pointer]
    ] as CFArray

    private let router: DeviceRouter
    private let settings: () -> MouseSettings
    private let hid: PrivateHID.Symbols?
    private let applier: PointerApplier
    private var client: IOHIDEventSystemClient?
    private var targets: [UInt64: HIDPointerTarget] = [:]
    /// False while the Mouse module is off: devices are still tracked (the Mouse page lists them),
    /// but keep their macOS values.
    var isApplying = true

    init(
        router: DeviceRouter, settings: @escaping () -> MouseSettings, applier: PointerApplier = PointerApplier(),
        hid: PrivateHID.Symbols? = PrivateHID.shared
    ) {
        self.router = router
        self.applier = applier
        self.settings = settings
        self.hid = hid
    }

    func start() {
        guard client == nil else { return }
        guard let hid else {
            Self.log.error(
                "Private HID symbols are unavailable on this macOS version; pointer settings are not applied")
            return
        }
        guard let client = hid.systemClientCreate(kCFAllocatorDefault)?.takeRetainedValue() else {
            Self.log.error("IOHIDEventSystemClientCreate failed; pointer settings are not applied")
            return
        }
        self.client = client
        hid.systemClientSetMatchingMultiple(client, Self.matching)
        hid.systemClientRegisterDeviceMatchingBlock(client, { [weak self] _, _, service in
            MainActor.assumeIsolated { self?.add(service) }
        }, nil, nil)
        hid.systemClientScheduleWithDispatchQueue(client, DispatchQueue.main)
        let services = hid.systemClientCopyServices(client)?.takeRetainedValue() as? [IOHIDServiceClient] ?? []
        services.forEach(add)
    }

    func target(for registryID: UInt64) -> PointerTarget? {
        targets[registryID]
    }

    /// Connected devices with their pointer targets.
    func connectedTargets() -> [(DeviceIdentity, PointerTarget)] {
        targets.compactMap { registryID, target in devices[registryID].map { ($0, target) } }
    }

    /// Writes original values back to every device this instance changed.
    func restoreAll() {
        for (registryID, target) in targets where !applier.restore(target) {
            Self.log.error("Restoring pointer settings failed for device \(registryID, privacy: .public)")
        }
    }

    /// Re-resolves and applies the current settings to every connected device.
    func reapplyAll() {
        for registryID in targets.keys { apply(to: registryID) }
    }

    private func add(_ service: IOHIDServiceClient) {
        guard let hid,
              let registryNumber = hid.serviceClientGetRegistryID(service)?.takeUnretainedValue() as? NSNumber,
              case let registryID = registryNumber.uint64Value,
              targets[registryID] == nil
        else { return }
        let property = { (key: String) -> Any? in
            hid.serviceClientCopyProperty(service, key as CFString)?.takeRetainedValue()
        }
        let identity = Self.identity(property: property)
        let target = HIDPointerTarget(service: service, hid: hid)
        targets[registryID] = target
        hid.serviceClientRegisterRemovalBlock(service, { [weak self] _, _, _ in
            MainActor.assumeIsolated { self?.remove(registryID) }
        }, nil, nil)
        Self.log.info("""
            Pointer device connected: \(identity.name, privacy: .public) \
            (\(identity.category.rawValue, privacy: .public), VID=\(identity.vendorID), PID=\(identity.productID), \
            transport=\(property("Transport") as? String ?? "?", privacy: .public), registryID=\(registryID))
            """)
        devices[registryID] = identity
        router.update(devices: devices)
        apply(to: registryID)
    }

    private func remove(_ registryID: UInt64) {
        guard let target = targets.removeValue(forKey: registryID) else { return }
        applier.forget(target)
        devices[registryID] = nil
        router.update(devices: devices)
    }

    private func apply(to registryID: UInt64) {
        guard isApplying else { return }
        guard let target = targets[registryID], let identity = devices[registryID] else { return }
        let pointer = ProfileResolver.resolve(for: identity, profiles: settings().profiles).pointer
        if !applier.apply(pointer, to: target) {
            Self.log.error("Applying pointer settings failed for \(identity.name, privacy: .public)")
        }
    }

    /// Built-in multitouch services (Digitizer/Touch Pad usage pair) are the trackpad; everything else is a mouse.
    /// Missing IDs read as 0, which is how the built-in "Apple Internal Keyboard / Trackpad" reports itself.
    nonisolated static func identity(property: (String) -> Any?) -> DeviceIdentity {
        let usagePairs = property("DeviceUsagePairs") as? [[String: Any]] ?? []
        let isMultitouch = usagePairs.contains {
            ($0["DeviceUsagePage"] as? Int) == kHIDPage_Digitizer
                && ($0["DeviceUsage"] as? Int) == kHIDUsage_Dig_TouchPad
        }
        let isBuiltIn = (property("Built-In") as? Bool) == true
        return DeviceIdentity(
            category: isBuiltIn && isMultitouch ? .trackpad : .mouse,
            vendorID: property("VendorID") as? Int ?? 0,
            productID: property("ProductID") as? Int ?? 0,
            serialNumber: property("SerialNumber") as? String,
            name: property("Product") as? String ?? String(localized: "Unknown device", bundle: .module)
        )
    }
}
