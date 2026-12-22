import SwiftUI
import DeskhandCore

/// Edits one profile, as a System Settings–style page. Controls show the effective value (own, else
/// inherited from the profiles listed before this one); an inherited value is captioned "from <profile>",
/// an own value gets an inline Reset back to inheriting.
struct MouseProfileEditor: View {
    let profile: MouseProfile
    let inheritance: ProfileInheritance
    let enabled: Bool
    let onChange: (MouseProfile) -> Void
    var testGesture: (GestureAction) -> Void = { _ in }
    var systemGestures = SystemGestures.live
    /// Window switcher shortcuts a swipe can open; empty while that module is off (the choice is hidden).
    var switcherShortcuts: [SwitcherShortcutChoice] = []

    var body: some View {
        Form {
            Section { header }
            Section(String(localized: "Pointer", bundle: .module)) { pointerGroup }
            Section(String(localized: "Scrolling", bundle: .module)) { scrollingGroup }
            Section(String(localized: "While scrolling, hold", bundle: .module)) {
                ForEach(ModifierKey.allCases, id: \.self) { modifierRow($0) }
            }
            if profile.match.category == .trackpad { gestureSections }
        }
        .formStyle(.grouped)
        .disabled(!enabled)
    }

    // MARK: Header

    private var header: some View {
        PageHeader(
            symbol: MouseController.symbol(for: profile.match.category), color: .gray, title: profile.name,
            subtitle: Self.identityLine(profile.match, inheritsFrom: inheritance.sourceNames))
    }

    static let vendorNames: [Int: String] = [0x046D: "Logitech", 0x05AC: "Apple"]

    /// `Logitech · 046D:B031 · inherits from Any mouse`; a profile for a whole category has no IDs.
    static func identityLine(_ match: DeviceMatch, inheritsFrom sources: [String]) -> String {
        var parts: [String] = []
        if let vendor = match.vendorID, let product = match.productID, vendor != 0 || product != 0 {
            if let name = vendorNames[vendor] { parts.append(name) }
            parts.append(String(format: "%04X:%04X", vendor, product))
        } else if match.vendorID != nil {
            parts.append(String(localized: "Built-in", bundle: .module))
        } else {
            parts.append(String(localized: "Any device", bundle: .module))
        }
        if !sources.isEmpty {
            let names = ListFormatter.localizedString(byJoining: sources)
            parts.append(String(localized: "inherits from \(names)", bundle: .module))
        }
        return parts.joined(separator: " · ")
    }

    static func showsReset(hasOwnValue: Bool, inheritanceIsEmpty: Bool) -> Bool {
        hasOwnValue && !inheritanceIsEmpty
    }

    // MARK: Pointer

    @ViewBuilder private var pointerGroup: some View {
        let inherited = inheritance.settings.pointer
        let accelerationOff = (profile.pointer.disableAcceleration ?? inherited.disableAcceleration) == true
        SettingRow(
            title: Text("Pointer acceleration", bundle: .module),
            caption: caption(own: profile.pointer.disableAcceleration) { $0.pointer.disableAcceleration },
            onReset: reset(own: profile.pointer.disableAcceleration) { $0.pointer.disableAcceleration = nil }
        ) {
            Toggle(isOn: Binding(
                get: { !accelerationOff },
                set: { on in edit { $0.pointer.disableAcceleration = !on } }
            )) { EmptyView() }
                .toggleStyle(.switch)
                .labelsHidden()
        }

        let speed = profile.pointer.speed ?? inherited.speed
        SettingRow(title: Text("System pointer speed", bundle: .module)) {
            Toggle(isOn: Binding(
                get: { speed == nil },
                set: { system in edit { $0.pointer.speed = system ? nil : (inherited.speed ?? 0.5) } }
            )) { EmptyView() }
                .toggleStyle(.switch)
                .labelsHidden()
                // An inherited speed cannot be overridden with "system" (nil means inherit), only with a value.
                .disabled(profile.pointer.speed == nil && inherited.speed != nil)
        }
        if let speed {
            SettingRow(
                title: Text("Speed", bundle: .module),
                caption: accelerationOff
                    ? String(localized: "only with acceleration on", bundle: .module)
                    : caption(own: profile.pointer.speed) { $0.pointer.speed },
                onReset: reset(own: profile.pointer.speed) { $0.pointer.speed = nil }
            ) {
                Slider(value: Binding(get: { speed }, set: { value in edit { $0.pointer.speed = value } }), in: 0...1)
                    .frame(width: 180)
                Text(speed.formatted(.number.precision(.fractionLength(2))))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 36, alignment: .trailing)
            }
            .disabled(accelerationOff)
        }
    }

    // MARK: Helpers

    func edit(_ change: (inout MouseProfile) -> Void) {
        var copy = profile
        change(&copy)
        onChange(copy)
    }

    /// "from <profile>" while the profile has no own value and an earlier profile sets it.
    func caption<T>(own: T?, field: @escaping (MouseProfile) -> T?) -> String? {
        own == nil ? ProfileInheritance.caption(for: inheritance.source(field)) : nil
    }

    /// The Reset action for an own value, when there is something to inherit instead.
    func reset<T>(own: T?, clear: @escaping (inout MouseProfile) -> Void) -> (() -> Void)? {
        guard Self.showsReset(hasOwnValue: own != nil, inheritanceIsEmpty: inheritance.isEmpty) else { return nil }
        return { edit(clear) }
    }
}

/// A form row: title with an optional caption underneath, an optional inline Reset, then the control.
struct SettingRow<Control: View>: View {
    let title: Text
    var caption: String?
    var onReset: (() -> Void)?
    @ViewBuilder var control: Control

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                if let onReset {
                    // Icon only, so two switches and a Reset still fit one row.
                    Button(action: onReset) {
                        Label { Text("Reset", bundle: .module) } icon: { Image(systemName: "arrow.counterclockwise") }
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .help(Text("Reset to the inherited value", bundle: .module))
                }
                control
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                title
                if let caption {
                    Text(caption).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
