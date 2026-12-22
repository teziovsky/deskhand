import SwiftUI
import DeskhandCore

extension MouseProfileEditor {
    static let distanceRange: ClosedRange<Double> = 1...30

    // MARK: Scrolling

    @ViewBuilder var scrollingGroup: some View {
        let inherited = inheritance.settings.scroll
        reverseRow(inherited: inherited)

        let mode = profile.verticalScrollMode
        let inheritedMode = VerticalScrollMode(
            acceleration: inherited.acceleration.vertical, speed: inherited.speed.vertical)
        // While inheriting, the segments show the inherited behaviour (nothing anywhere = System).
        let shown = mode != .inherit ? mode : (inheritedMode == .inherit ? .system : inheritedMode)
        SettingRow(
            title: Text("Vertical acceleration", bundle: .module),
            caption: mode == .inherit
                ? ProfileInheritance.caption(
                    for: inheritance.source { $0.scroll.acceleration.vertical ?? $0.scroll.speed.vertical })
                : nil,
            onReset: Self.showsReset(hasOwnValue: mode != .inherit, inheritanceIsEmpty: inheritance.isEmpty)
                ? { edit { $0.setVerticalScrollMode(.inherit, inherited: inherited) } }
                : nil
        ) {
            Picker(selection: Binding(
                get: { shown },
                set: { newMode in edit { $0.setVerticalScrollMode(newMode, inherited: inherited) } }
            )) {
                ForEach(VerticalModeSegments.options(for: shown), id: \.self) { option in
                    segmentTitle(option).tag(option)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }

        if shown == .linear {
            let own = profile.scroll.speed.vertical
            let effective = own ?? inherited.speed.vertical ?? VerticalScrollMode.defaultLinearSpeed
            let distance = min(max(effective, Self.distanceRange.lowerBound), Self.distanceRange.upperBound)
            SettingRow(
                title: Text("Scroll distance per notch", bundle: .module),
                caption: caption(own: own) { $0.scroll.speed.vertical },
                onReset: mode == .linear ? nil : reset(own: own) { $0.scroll.speed.vertical = nil }
            ) {
                Slider(
                    value: Binding(get: { distance },
                        set: { value in edit { $0.scroll.speed.vertical = value.rounded() } }),
                    in: Self.distanceRange, step: 1)
                    .frame(width: 180)
                Text("\(Int(distance)) pt", bundle: .module)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        }
    }

    private func segmentTitle(_ mode: VerticalScrollMode) -> Text {
        switch mode {
        case .linear: Text("Linear", bundle: .module)
        case .system, .inherit: Text("System", bundle: .module)
        case .scaled(let factor): Text(verbatim: "×\(Self.number(factor))")
        }
    }

    /// One row, two switches; Reset puts both axes back to inheriting.
    private func reverseRow(inherited: ScrollSettings) -> some View {
        let ownVertical = profile.scroll.reverseVertical
        let ownHorizontal = profile.scroll.reverseHorizontal
        let hasOwn = ownVertical != nil || ownHorizontal != nil
        let source = inheritance.source { $0.scroll.reverseVertical ?? $0.scroll.reverseHorizontal }
        return SettingRow(
            title: Text("Reverse direction", bundle: .module),
            caption: hasOwn ? nil : ProfileInheritance.caption(for: source),
            onReset: Self.showsReset(hasOwnValue: hasOwn, inheritanceIsEmpty: inheritance.isEmpty)
                ? { edit { $0.scroll.reverseVertical = nil; $0.scroll.reverseHorizontal = nil } }
                : nil
        ) {
            Toggle(isOn: Binding(
                get: { ownVertical ?? inherited.reverseVertical ?? false },
                set: { value in edit { $0.scroll.reverseVertical = value } }
            )) { Text("Vertical", bundle: .module) }
                .toggleStyle(.switch)
            Toggle(isOn: Binding(
                get: { ownHorizontal ?? inherited.reverseHorizontal ?? false },
                set: { value in edit { $0.scroll.reverseHorizontal = value } }
            )) { Text("Horizontal", bundle: .module) }
                .toggleStyle(.switch)
        }
    }

    // MARK: Modifiers

    func modifierRow(_ key: ModifierKey) -> some View {
        let inherited = inheritance.settings.scroll
        let own = profile.scroll.modifiers[key]
        let source = inheritance.source { $0.scroll.modifiers[key] }
        return SettingRow(
            title: Text(Self.title(of: key)),
            caption: own == nil && source != nil
                ? ProfileInheritance.caption(for: source).map { "\($0): \(Self.describe(inherited.modifiers[key]))" }
                : nil
        ) {
            if case .changeSpeed(let multiplier) = own {
                multiplierEditor(multiplier, for: key)
            }
            Picker(selection: Binding(
                get: { ModifierChoice(own) },
                set: { choice in edit { $0.setModifier(choice, for: key, inherited: inherited) } }
            )) {
                inheritTitle(source: source).tag(ModifierChoice.inherit)
                Text("Change speed", bundle: .module).tag(ModifierChoice.changeSpeed)
                Text("Scroll horizontally", bundle: .module).tag(ModifierChoice.scrollHorizontally)
                Text("Nothing", bundle: .module).tag(ModifierChoice.nothing)
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    /// "As in Any mouse" when an earlier profile sets the key, else "macOS default".
    private func inheritTitle(source: String?) -> Text {
        if let source { Text("As in \(source)", bundle: .module) } else { Text("macOS default", bundle: .module) }
    }

    private func multiplierEditor(_ multiplier: Double, for key: ModifierKey) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: "×")
                .foregroundStyle(.secondary)
            TextField("", value: Binding(
                get: { multiplier },
                set: { value in edit { $0.scroll.modifiers[key] = .changeSpeed(multiplier: value) } }
            ), format: .number.precision(.fractionLength(0...2)))
                .multilineTextAlignment(.trailing)
                .frame(width: 44)
                .accessibilityLabel(Text("Speed multiplier", bundle: .module))
            Stepper("", value: Binding(
                get: { multiplier },
                set: { value in
                    edit { $0.scroll.modifiers[key] = .changeSpeed(multiplier: (value * 10).rounded() / 10) }
                }
            ), in: ModifierAction.multiplierRange, step: 0.1)
                .labelsHidden()
        }
    }

    static func title(of key: ModifierKey) -> String {
        switch key {
        case .option: String(localized: "⌥ Option", bundle: .module)
        case .shift: String(localized: "⇧ Shift", bundle: .module)
        case .control: String(localized: "⌃ Control", bundle: .module)
        case .command: String(localized: "⌘ Command", bundle: .module)
        }
    }

    /// The effective action in words; no entry anywhere means nothing happens.
    static func describe(_ action: ModifierAction?) -> String {
        switch action {
        case .some(.changeSpeed(let multiplier)):
            String(localized: "Change speed ×\(number(multiplier))", bundle: .module)
        case .some(.scrollHorizontally): String(localized: "Scroll horizontally", bundle: .module)
        case .some(.none), nil: String(localized: "Nothing", bundle: .module)
        }
    }

    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }
}
