import Foundation
import IOKit
import DeskhandCore

/// The real DDC path on Apple silicon: `IOAVService` of the monitor's `DCPAVServiceProxy`
/// (private IOKit functions, loaded at runtime so a missing symbol only disables DDC).
extension DDCTransport {
    private typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias Transfer = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private nonisolated struct Symbols: @unchecked Sendable {
        let create: Create
        let write: Transfer
        let read: Transfer

        static let shared: Symbols? = {
            guard let iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW),
                  let create = dlsym(iokit, "IOAVServiceCreateWithService"),
                  let write = dlsym(iokit, "IOAVServiceWriteI2C"),
                  let read = dlsym(iokit, "IOAVServiceReadI2C") else { return nil }
            return Symbols(
                create: unsafeBitCast(create, to: Create.self), write: unsafeBitCast(write, to: Transfer.self),
                read: unsafeBitCast(read, to: Transfer.self))
        }()
    }

    static var isAvailable: Bool { Symbols.shared != nil }

    /// Holds the AV service for the bus queue (CF objects are thread-safe to use, not `Sendable`).
    private nonisolated final class Service: @unchecked Sendable {
        let reference: CFTypeRef

        init(_ reference: CFTypeRef) {
            self.reference = reference
        }
    }

    /// The monitor whose EDID matches `key` (the `sameModelIndex`-th of identical ones), or nil.
    static func live(for key: DisplayKey, sameModelIndex: Int = 0) -> DDCTransport? {
        guard let symbols = Symbols.shared,
              let reference = avService(for: key, index: sameModelIndex, symbols: symbols) else { return nil }
        let service = Service(reference)
        return DDCTransport(
            write: { bytes in
                var data = bytes
                return symbols.write(service.reference, 0x37, 0x51, &data, UInt32(data.count)) == kIOReturnSuccess
            },
            read: { count in
                var data = [UInt8](repeating: 0, count: count)
                guard symbols.read(service.reference, 0x37, 0x51, &data, UInt32(count)) == kIOReturnSuccess
                else { return nil }
                return data
            },
            pause: DDCTransport.waiting,
            now: { ProcessInfo.processInfo.systemUptime })
    }

    /// Pairs the display's framebuffer (EDID product and serial) with the nearest external AV service
    /// in the IORegistry (the longest shared registry path), as MonitorControl does.
    private static func avService(for key: DisplayKey, index: Int, symbols: Symbols) -> CFTypeRef? {
        // The framebuffer class differs by chip (M4 Pro: IOMobileFramebufferShim; others: AppleCLCD2).
        let allFramebuffers = services(named: "IOMobileFramebufferShim") + services(named: "AppleCLCD2")
        let allProxies = services(named: "DCPAVServiceProxy")
        defer { (allFramebuffers + allProxies).forEach { IOObjectRelease($0.entry) } }
        // Identical monitors are told apart by order (registry path), as the displays are by position.
        let framebuffers = allFramebuffers.filter { matches($0.entry, key) }.sorted { $0.path < $1.path }
        let proxies = allProxies.filter {
            IORegistryEntryCreateCFProperty($0.entry, "Location" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String == "External"
        }
        guard framebuffers.indices.contains(index) else { return nil }
        let framebuffer = framebuffers[index]
        // On Apple silicon the framebuffer sits under `dispextN@…` and its AV service under
        // `dcpextN@…/dispextN:dcpav-service-epic`: the shared `dispextN` pairs them (spike 2026-11-29,
        // M4 Pro); the longest shared path is the fallback.
        let token = displayPipe(in: framebuffer.path)
        let best = proxies.first { token != nil && displayPipe(in: $0.path) == token }
            ?? proxies.max { commonPrefix($0.path, framebuffer.path) < commonPrefix($1.path, framebuffer.path) }
        guard let best else { return nil }
        return symbols.create(kCFAllocatorDefault, best.entry)?.takeRetainedValue()
    }

    private static func services(named name: String) -> [(entry: io_service_t, path: String)] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(name), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var result: [(io_service_t, String)] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            var path = [CChar](repeating: 0, count: 1024)
            IORegistryEntryGetPath(entry, kIOServicePlane, &path)
            result.append((entry, path.withUnsafeBufferPointer { String(validatingCString: $0.baseAddress!) } ?? ""))
        }
        return result
    }

    private static func matches(_ entry: io_service_t, _ key: DisplayKey) -> Bool {
        guard let attributes = IORegistryEntryCreateCFProperty(
            entry, "DisplayAttributes" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
            let product = attributes["ProductAttributes"] as? [String: Any] else { return false }
        let productID = (product["ProductID"] as? NSNumber)?.uint32Value
        let serial = (product["SerialNumber"] as? NSNumber)?.uint32Value ?? 0
        // Serials made up for identical monitors (high bit) are not in the EDID.
        let realSerial = key.serial & 0x8000_0000 == 0 ? key.serial : 0
        return productID == key.model && (realSerial == 0 || serial == realSerial)
    }

    /// "dispext0", "dispext1", … from a registry path.
    nonisolated static func displayPipe(in path: String) -> String? {
        guard let range = path.range(of: #"dispext[0-9]+"#, options: .regularExpression) else { return nil }
        return String(path[range])
    }

    private static func commonPrefix(_ lhs: String, _ rhs: String) -> Int {
        zip(lhs, rhs).prefix { $0 == $1 }.count
    }
}
