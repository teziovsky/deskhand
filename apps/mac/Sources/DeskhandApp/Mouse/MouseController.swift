import Foundation
import DeskhandCore

/// One row of the Mouse page's lists.
struct DeviceRow: Identifiable, Equatable {
    let id: UUID
    let name: String
    let subtitle: String
    let symbol: String
    let isConnected: Bool
}

/// Edits the per-device mouse profiles: every change is saved, published to the live
/// settings box (scroll tap) and re-applied to the connected pointer devices.
@Observable
final class MouseController {
    private(set) var settings: MouseSettings
    private(set) var connected: [DeviceIdentity] = []
    private(set) var saveError: String?
    /// The Mouse page's navigation path: the profile being edited, if any. Change it with `navigate(to:)`.
    private(set) var path: [UUID] = []
    /// Pages left with Back, reopened by Forward (System Settings' back/forward buttons).
    private var forward: [UUID] = []

    var canGoBack: Bool { !path.isEmpty }
    var canGoForward: Bool { !forward.isEmpty }

    /// From the navigation stack: a pop keeps what was left for Forward, anything else clears it.
    func navigate(to newPath: [UUID]) {
        if newPath.count < path.count, Array(path.prefix(newPath.count)) == newPath {
            forward = Array(path.dropFirst(newPath.count)) + forward
        } else if newPath != path {
            forward = []
        }
        path = newPath
    }

    func goBack() {
        guard let last = path.popLast() else { return }
        forward.insert(last, at: 0)
    }

    func goForward() {
        guard !forward.isEmpty else { return }
        path.append(forward.removeFirst())
    }
    /// False when the private HID symbols are missing on this macOS version.
    let isAvailable: Bool

    /// Runs a gesture's action now (the gestures page's Test button).
    @ObservationIgnored var testGesture: (GestureAction) -> Void = { _ in }
    /// The window switcher's shortcuts a swipe can open; empty while that module is off.
    @ObservationIgnored var switcherShortcuts: () -> [SwitcherShortcutChoice] = { [] }
    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let box: MouseSettingsBox
    @ObservationIgnored private let applier: PointerApplier
    @ObservationIgnored private let targets: () -> [(DeviceIdentity, PointerTarget)]

    init(
        store: SettingsStore, box: MouseSettingsBox, applier: PointerApplier,
        targets: @escaping () -> [(DeviceIdentity, PointerTarget)],
        isAvailable: Bool
    ) {
        self.store = store
        self.box = box
        self.applier = applier
        self.targets = targets
        self.isAvailable = isAvailable
        settings = store.settings.mouse
    }

    /// Called by the device tracker whenever a pointer device connects or disconnects.
    func setConnected(_ devices: [DeviceIdentity]) {
        connected = devices.sorted {
            ($0.name, $0.productID, $0.serialNumber ?? "") < ($1.name, $1.productID, $1.serialNumber ?? "")
        }
    }

    func isConnected(_ profile: MouseProfile) -> Bool {
        connected.contains { ProfileResolver.matches(profile.match, $0) }
    }

    /// Connected devices only the generic (category-wide) profiles match.
    var devicesWithoutProfile: [DeviceIdentity] {
        let specific = settings.profiles.filter { !Self.isGeneric($0.match) }
        return connected.filter { device in !specific.contains { ProfileResolver.matches($0.match, device) } }
    }

    /// Profiles for one device, in list order.
    var deviceRows: [DeviceRow] {
        settings.profiles.filter { !Self.isGeneric($0.match) }.map { profile in
            let connected = isConnected(profile)
            return DeviceRow(
                id: profile.id, name: profile.name,
                subtitle: connected
                    ? String(localized: "connected", bundle: .module)
                    : String(localized: "not connected", bundle: .module),
                symbol: Self.symbol(for: profile.match.category), isConnected: connected)
        }
    }

    /// Profiles for a whole category ("Any mouse"): the defaults the device profiles build on.
    var defaultRows: [DeviceRow] {
        settings.profiles.filter { Self.isGeneric($0.match) }.map { profile in
            DeviceRow(
                id: profile.id, name: profile.name,
                subtitle: profile.match.category == .trackpad
                    ? String(localized: "defaults for every trackpad", bundle: .module)
                    : String(localized: "defaults for every mouse", bundle: .module),
                symbol: Self.symbol(for: profile.match.category), isConnected: isConnected(profile))
        }
    }

    static func symbol(for category: DeviceCategory) -> String {
        category == .trackpad ? "rectangle.and.hand.point.up.left" : "computermouse"
    }

    func update(_ profile: MouseProfile) {
        var updated = settings
        guard let index = updated.profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        updated.profiles[index] = profile
        commit(updated)
    }

    func addProfile(for device: DeviceIdentity) {
        let profile = MouseProfile(
            name: device.name,
            match: DeviceMatch(
                category: device.category, vendorID: device.vendorID, productID: device.productID,
                serialNumber: device.serialNumber))
        var updated = settings
        updated.profiles.append(profile)
        if commit(updated) { navigate(to: [profile.id]) }
    }

    /// Reloads the settings from the store (e.g. after the file was re-read).
    func refresh() {
        settings = store.settings.mouse
        let exists = { (id: UUID) in self.settings.profiles.contains { $0.id == id } }
        path.removeAll { !exists($0) }
        forward.removeAll { !exists($0) }
    }

    @discardableResult
    private func commit(_ mouse: MouseSettings) -> Bool {
        var app = store.settings
        app.mouse = mouse
        do {
            try store.save(app)
        } catch {
            saveError = error.localizedDescription
            return false
        }
        saveError = nil
        settings = store.settings.mouse
        box.set(settings)
        reapply()
        return true
    }

    private func reapply() {
        // Switched off: devices keep their macOS values until the module is back.
        guard settings.enabled else { return }
        for (device, target) in targets() {
            _ = applier.apply(ProfileResolver.resolve(for: device, profiles: settings.profiles).pointer, to: target)
        }
    }

    private static func isGeneric(_ match: DeviceMatch) -> Bool {
        match.vendorID == nil && match.productID == nil && match.serialNumber == nil
    }
}
