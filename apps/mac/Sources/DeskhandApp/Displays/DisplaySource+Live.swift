import AppKit
import Observation
import DeskhandCore

/// Brightness of any display macOS itself can dim (built-in, Apple Studio Display, LG UltraFine, …)
/// through the private DisplayServices framework.
@Observable final class DisplayServicesBrightness: BrightnessBackend {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias CanChange = @convention(c) (CGDirectDisplayID) -> Bool

    private struct Symbols {
        let get: Get
        let set: Set
        let canChange: CanChange?

        static let shared: Symbols? = {
            let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
            guard let library = dlopen(path, RTLD_NOW),
                  let get = dlsym(library, "DisplayServicesGetBrightness"),
                  let set = dlsym(library, "DisplayServicesSetBrightness") else { return nil }
            return Symbols(
                get: unsafeBitCast(get, to: Get.self), set: unsafeBitCast(set, to: Set.self),
                canChange: dlsym(library, "DisplayServicesCanChangeBrightness").map { unsafeBitCast($0,
                    to: CanChange.self) })
        }()
    }

    @ObservationIgnored private let display: CGDirectDisplayID
    @ObservationIgnored private let symbols: Symbols
    private(set) var error: String?

    /// Nil when macOS cannot dim this display (then DDC is the way).
    init?(display: CGDirectDisplayID, builtIn: Bool) {
        guard let symbols = Symbols.shared else { return nil }
        // Without the "can change" check only the built-in display is assumed to work.
        guard symbols.canChange?(display) ?? builtIn else { return nil }
        self.display = display
        self.symbols = symbols
    }

    func read() async -> Double? {
        var value: Float = 0
        return symbols.get(display, &value) == 0 ? Double(value) : nil
    }

    func write(_ value: Double) {
        error = symbols.set(display, Float(value)) == 0
            ? nil : String(localized: "The display did not take the brightness change.", bundle: .module)
    }
}

extension DisplaySource {
    static let live = DisplaySource(
        list: { DisplaySystem.descriptions() },
        backend: { description in
            // Whatever macOS can dim itself first; DDC/CI for every other monitor.
            if let native = DisplayServicesBrightness(display: description.id, builtIn: description.isBuiltIn) {
                return native
            }
            guard !description.isBuiltIn else { return nil }
            return DDCTransport.live(for: description.key, sameModelIndex: description.sameModelIndex)
                .map { DDCChannel(transport: $0) }
        })
}

/// Reads displays and modes from CoreGraphics (CGS mode descriptions give depth and scale).
enum DisplaySystem {
    private typealias Count = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Int32>) -> Void
    private typealias Describe = @convention(c) (CGDirectDisplayID, Int32, UnsafeMutableRawPointer, Int32) -> Void

    private static let coreGraphics = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW)

    static func descriptions() -> [DisplayDescription] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        // Active displays only: one that is asleep or off is not listed.
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return [] }
        let found = ids.prefix(Int(count)).compactMap(description)
        return distinguishIdentical(found)
    }

    /// Two identical monitors without an EDID serial would share a key: give each a serial from its
    /// position, and tell DDC which of the same model it is.
    static func distinguishIdentical(_ found: [DisplayDescription]) -> [DisplayDescription] {
        var seen: [DisplayKey: Int] = [:]
        var sameModel: [UInt32: Int] = [:]
        return found.sorted { $0.frame.minX < $1.frame.minX }.map { description in
            var key = description.key
            let duplicate = seen[key, default: 0]
            seen[description.key] = duplicate + 1
            if duplicate > 0 { key.serial = 0x8000_0000 | UInt32(duplicate) }
            let index = sameModel[description.key.model, default: 0]
            sameModel[description.key.model] = index + 1
            return DisplayDescription(
                id: description.id, key: key, name: description.name, isBuiltIn: description.isBuiltIn,
                hasNotch: description.hasNotch, frame: description.frame, modes: description.modes,
                currentModeID: description.currentModeID, sameModelIndex: index)
        }
    }

    private static func description(_ id: CGDirectDisplayID) -> DisplayDescription? {
        // Mirrored displays (other than the main one of the set) are not listed separately.
        guard CGDisplayMirrorsDisplay(id) == kCGNullDirectDisplay else { return nil }
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }
        let builtIn = CGDisplayIsBuiltin(id) != 0
        let hasNotch = (screen?.safeAreaInsets.top ?? 0) > 0
        let key = DisplayKey(vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id),
                             serial: CGDisplaySerialNumber(id))
        let name = screen?.localizedName ?? String(localized: "Display", bundle: .module)
        return DisplayDescription(
            id: id, key: key, name: name, isBuiltIn: builtIn, hasNotch: hasNotch,
            frame: screen?.frame ?? CGDisplayBounds(id), modes: modes(id, hasNotch: hasNotch),
            currentModeID: currentMode(id))
    }

    /// Every mode the system lists (with the duplicate low-resolution ones), numbered by position. Real
    /// pixel sizes come from `CGDisplayMode`; the colour depth from the CGS mode description (the
    /// public API no longer tells it). Spike 2026-11-29: CGS's scale field is wrong for external displays.
    static func modes(_ id: CGDirectDisplayID, hasNotch: Bool) -> [DisplayModeInfo] {
        let depths = cgsDepths(id)
        return systemModes(id).enumerated().map { index, mode in
            let refresh = Int(mode.refreshRate.rounded())
            let depth = depths["\(mode.width)x\(mode.height)@\(refresh)"] ?? depths["\(mode.width)x\(mode.height)"] ?? 8
            return DisplayModeInfo(
                id: Int32(index), width: mode.width, height: mode.height, pixelWidth: mode.pixelWidth,
                pixelHeight: mode.pixelHeight, refresh: refresh, depth: depth,
                usable: mode.isUsableForDesktopGUI(), hasNotch: hasNotch)
        }
    }

    /// The system's mode list; a mode's number is its position here.
    nonisolated static func systemModes(_ id: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        return CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] ?? []
    }

    /// Colour depth per size and refresh, from the CGS descriptions (depth field ≥ 8 → 10-bit).
    private static func cgsDepths(_ id: CGDirectDisplayID) -> [String: Int] {
        guard let count = dlsym(coreGraphics, "CGSGetNumberOfDisplayModes"),
              let describe = dlsym(coreGraphics, "CGSGetDisplayModeDescriptionOfLength") else { return [:] }
        var total: Int32 = 0
        unsafeBitCast(count, to: Count.self)(id, &total)
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: 212, alignment: 8)
        defer { buffer.deallocate() }
        var depths: [String: Int] = [:]
        for index in 0..<total {
            // Zeroed each time, so a failed call cannot repeat the previous mode.
            buffer.initializeMemory(as: UInt8.self, repeating: 0, count: 212)
            unsafeBitCast(describe, to: Describe.self)(id, index, buffer, 212)
            let width = buffer.load(fromByteOffset: 8, as: UInt32.self)
            let height = buffer.load(fromByteOffset: 12, as: UInt32.self)
            let depth = buffer.load(fromByteOffset: 16, as: UInt32.self) >= 8 ? 10 : 8
            let refresh = buffer.load(fromByteOffset: 190, as: UInt16.self)
            for key in ["\(width)x\(height)@\(refresh)", "\(width)x\(height)"] {
                depths[key] = max(depths[key] ?? 0, depth)
            }
        }
        return depths
    }

    /// The current mode's number in `systemModes`.
    private static func currentMode(_ id: CGDirectDisplayID) -> Int32? {
        guard let current = CGDisplayCopyDisplayMode(id) else { return nil }
        let index = systemModes(id).firstIndex {
            $0.ioDisplayModeID == current.ioDisplayModeID && $0.width == current.width
                && $0.pixelWidth == current.pixelWidth && $0.refreshRate == current.refreshRate
        }
        return index.map(Int32.init)
    }
}

/// Calls back on the main actor after the display configuration changed.
final class DisplayReconfigurationObserver {
    private static var handlers: [UUID: () -> Void] = [:]
    private static var registered = false
    private let token = UUID()

    init(onChange: @escaping () -> Void) {
        Self.handlers[token] = onChange
        guard !Self.registered else { return }
        Self.registered = true
        CGDisplayRegisterReconfigurationCallback({ _, flags, _ in
            guard !flags.contains(.beginConfigurationFlag) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { DisplayReconfigurationObserver.handlers.values.forEach { $0() } }
            }
        }, nil)
    }

    isolated deinit {
        Self.handlers[token] = nil
    }
}
