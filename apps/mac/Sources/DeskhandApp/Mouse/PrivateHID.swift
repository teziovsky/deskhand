import CoreGraphics
import Darwin
import HIDShim

/// HID SPI resolved at runtime. `shared == nil` means mouse control is unavailable on this macOS version.
nonisolated enum PrivateHID {
    struct Symbols {
        let copyIOHIDEvent: HIDShimCGEventCopyIOHIDEventFn
        let getSenderID: HIDShimIOHIDEventGetSenderIDFn
        let systemClientCreate: HIDShimIOHIDEventSystemClientCreateFn
        let systemClientCopyServices: HIDShimIOHIDEventSystemClientCopyServicesFn
        let systemClientSetMatching: HIDShimIOHIDEventSystemClientSetMatchingFn
        let systemClientSetMatchingMultiple: HIDShimIOHIDEventSystemClientSetMatchingMultipleFn
        let systemClientScheduleWithDispatchQueue: HIDShimIOHIDEventSystemClientScheduleWithDispatchQueueFn
        let systemClientRegisterDeviceMatchingBlock: HIDShimIOHIDEventSystemClientRegisterDeviceMatchingBlockFn
        let serviceClientRegisterRemovalBlock: HIDShimIOHIDServiceClientRegisterRemovalBlockFn
        let serviceClientCopyProperty: HIDShimIOHIDServiceClientCopyPropertyFn
        let serviceClientSetProperty: HIDShimIOHIDServiceClientSetPropertyFn
        let serviceClientGetRegistryID: HIDShimIOHIDServiceClientGetRegistryIDFn

        /// Fails if any symbol is missing.
        init?(lookup: (String) -> UnsafeMutableRawPointer?) {
            func resolve<Function>(_ name: String, as _: Function.Type) -> Function? {
                lookup(name).map { unsafeBitCast($0, to: Function.self) }
            }
            guard
                let copyIOHIDEvent = resolve("CGEventCopyIOHIDEvent", as: HIDShimCGEventCopyIOHIDEventFn.self),
                let getSenderID = resolve("IOHIDEventGetSenderID", as: HIDShimIOHIDEventGetSenderIDFn.self),
                let systemClientCreate = resolve(
                    "IOHIDEventSystemClientCreate", as: HIDShimIOHIDEventSystemClientCreateFn.self),
                let systemClientCopyServices = resolve(
                    "IOHIDEventSystemClientCopyServices", as: HIDShimIOHIDEventSystemClientCopyServicesFn.self),
                let systemClientSetMatching = resolve(
                    "IOHIDEventSystemClientSetMatching", as: HIDShimIOHIDEventSystemClientSetMatchingFn.self),
                let systemClientSetMatchingMultiple = resolve(
                    "IOHIDEventSystemClientSetMatchingMultiple",
                    as: HIDShimIOHIDEventSystemClientSetMatchingMultipleFn.self),
                let systemClientScheduleWithDispatchQueue = resolve(
                    "IOHIDEventSystemClientScheduleWithDispatchQueue",
                    as: HIDShimIOHIDEventSystemClientScheduleWithDispatchQueueFn.self),
                let systemClientRegisterDeviceMatchingBlock = resolve(
                    "IOHIDEventSystemClientRegisterDeviceMatchingBlock",
                    as: HIDShimIOHIDEventSystemClientRegisterDeviceMatchingBlockFn.self),
                let serviceClientRegisterRemovalBlock = resolve(
                    "IOHIDServiceClientRegisterRemovalBlock", as: HIDShimIOHIDServiceClientRegisterRemovalBlockFn.self),
                let serviceClientCopyProperty = resolve(
                    "IOHIDServiceClientCopyProperty", as: HIDShimIOHIDServiceClientCopyPropertyFn.self),
                let serviceClientSetProperty = resolve(
                    "IOHIDServiceClientSetProperty", as: HIDShimIOHIDServiceClientSetPropertyFn.self),
                let serviceClientGetRegistryID = resolve(
                    "IOHIDServiceClientGetRegistryID", as: HIDShimIOHIDServiceClientGetRegistryIDFn.self)
            else { return nil }
            self.copyIOHIDEvent = copyIOHIDEvent
            self.getSenderID = getSenderID
            self.systemClientCreate = systemClientCreate
            self.systemClientCopyServices = systemClientCopyServices
            self.systemClientSetMatching = systemClientSetMatching
            self.systemClientSetMatchingMultiple = systemClientSetMatchingMultiple
            self.systemClientScheduleWithDispatchQueue = systemClientScheduleWithDispatchQueue
            self.systemClientRegisterDeviceMatchingBlock = systemClientRegisterDeviceMatchingBlock
            self.serviceClientRegisterRemovalBlock = serviceClientRegisterRemovalBlock
            self.serviceClientCopyProperty = serviceClientCopyProperty
            self.serviceClientSetProperty = serviceClientSetProperty
            self.serviceClientGetRegistryID = serviceClientGetRegistryID
        }

        /// The IOHID sender (service registry ID) of a pointer event; nil for key/flags events or when unknown.
        func senderID(of event: CGEvent) -> UInt64? {
            switch event.type {
            case .keyDown, .keyUp, .flagsChanged:
                return nil
            default:
                guard let hidEvent = copyIOHIDEvent(event)?.takeRetainedValue() else { return nil }
                return getSenderID(hidEvent)
            }
        }
    }

    static let shared: Symbols? = Symbols { dlsym(defaultHandle, $0) }

    /// `RTLD_DEFAULT` is a macro Swift cannot import.
    static var defaultHandle: UnsafeMutableRawPointer? { UnsafeMutableRawPointer(bitPattern: -2) }
}
