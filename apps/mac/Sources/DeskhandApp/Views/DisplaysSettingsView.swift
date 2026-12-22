import SwiftUI
import DeskhandCore

/// Texts for modes and displays shared by the menu and the pages.
enum DisplayText {
    static func modeTitle(_ mode: DisplayModeInfo) -> String {
        var parts = ["\(mode.width) × \(mode.height)", "\(mode.refresh) Hz"]
        if mode.depth == 10 { parts.append("10-bit") }
        parts.append(mode.hiDPI ? "HiDPI" : "LoDPI")
        return parts.joined(separator: " · ")
    }

    /// The short value the menu shows next to "Mode" (mockup `Main`): size, refresh (ProMotion on the
    /// built-in display) and 10-bit when it is.
    static func menuValue(_ mode: DisplayModeInfo, builtIn: Bool) -> String {
        var parts = ["\(mode.width) × \(mode.height)"]
        if builtIn && mode.refresh >= 120 {
            parts.append("ProMotion")
        } else {
            parts.append("\(mode.refresh) Hz")
            if mode.depth == 10 { parts.append("10-bit") }
        }
        return parts.joined(separator: " · ")
    }

    static func aspect(_ aspect: ModeFilter.Aspect) -> String {
        switch aspect {
        case .wide16x9: "16:9"
        case .wide16x10: "16:10"
        case .notch: String(localized: "Notch", bundle: .module)
        case .other: String(localized: "Other", bundle: .module)
        }
    }
}

/// The Displays page: shared brightness, blue light and mode settings, then each display as a pushed page.
struct DisplaysSettingsView: View {
    let model: DisplaysPageModel
    @Environment(ModulesModel.self) private var modules

    var body: some View {
        NavigationStack(path: Binding(get: { model.path }, set: model.navigate)) {
            Form {
                Section {
                    PageHeader(
                        symbol: MainWindowSection.displays.symbol, color: MainWindowSection.displays.tileColor,
                        title: MainWindowSection.displays.title,
                        subtitle: String(localized: "Brightness, colour and modes of every display", bundle: .module))
                }
                ModuleSwitchSection(module: .displays)
                if let error = model.saveError { Section { WarningRow(text: error) } }
                Group { sections }.disabled(!modules.isEnabled(.displays))
            }
            .formStyle(.grouped)
            .navigationTitle(MainWindowSection.displays.title)
            .modifier(DisplaysChrome(model: model))
            .navigationDestination(for: String.self) { key in
                if let display = model.display(for: key) {
                    DisplayPageView(model: model, display: display).modifier(DisplaysChrome(model: model))
                }
            }
        }
    }

    @ViewBuilder private var sections: some View {
                Section(String(localized: "Brightness", bundle: .module)) { brightnessRows }
                Section(String(localized: "Blue light filter", bundle: .module)) { blueLightRows }
                Section(String(localized: "Menu bar", bundle: .module)) { menuRows }
                Section(String(localized: "Display modes", bundle: .module)) {
                    Picker(selection: Binding(get: { model.settings.revertDelay }, set: model.setRevertDelay)) {
                        ForEach(DisplaysPageModel.revertDelays, id: \.self) { seconds in
                            Text("\(seconds) s", bundle: .module).tag(seconds)
                        }
                    } label: {
                        Text("Undo a mode change I don’t confirm after", bundle: .module)
                    }
                }
                Section(String(localized: "Displays", bundle: .module)) {
                    ForEach(model.manager.displays) { display in
                        NavigationLink(value: display.key.id) {
                            LabeledContent {
                                Text(display.currentMode.map(DisplayText.modeTitle) ?? "")
                            } label: {
                                Label { Text(display.name) } icon: {
                                    Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                                }
                            }
                        }
                    }
                }
    }

    @ViewBuilder private var brightnessRows: some View {
        Toggle(isOn: Binding(get: { model.settings.linkBrightness }, set: model.setLinked)) {
            Text("Link brightness of all displays", bundle: .module)
        }
        .toggleStyle(.switch)
        Toggle(isOn: Binding(get: { model.settings.brightnessKeys }, set: model.setBrightnessKeys)) {
            Text("Change brightness with the keyboard keys", bundle: .module)
            Text("Off: the keys work as macOS has them.", bundle: .module)
        }
        .toggleStyle(.switch)
        Picker(selection: Binding(get: { model.settings.keysTarget }, set: model.setKeysTarget)) {
            Text("Display under the pointer", bundle: .module).tag(KeysTarget.pointer)
            Text("All displays", bundle: .module).tag(KeysTarget.all)
        } label: {
            Text("Brightness keys control", bundle: .module)
        }
        .disabled(model.settings.linkBrightness || !model.settings.brightnessKeys)
        Toggle(isOn: Binding(get: { model.settings.showOverlay }, set: model.setShowOverlay)) {
            Text("Show overlay when brightness changes", bundle: .module)
        }
        .toggleStyle(.switch)
    }

    @ViewBuilder private var menuRows: some View {
        Toggle(isOn: Binding(get: { model.settings.showInMenu }, set: model.setShowInMenu)) {
            Text("Show displays in the menu bar menu", bundle: .module)
            Text("Brightness, modes and the blue light filter, under the icon.", bundle: .module)
        }
        .toggleStyle(.switch)
    }

    @ViewBuilder private var blueLightRows: some View {
        Toggle(isOn: Binding(get: { model.settings.blueLight.enabled }, set: model.setBlueLight)) {
            Text("Blue light filter", bundle: .module)
        }
        .toggleStyle(.switch)
        LabeledContent {
            HStack {
                Slider(value: Binding(get: { model.settings.blueLight.strength }, set: model.setStrength), in: 0...1)
                    .frame(width: 180)
                Text(model.settings.blueLight.strength, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
            }
        } label: {
            Text("Strength", bundle: .module)
        }
        .disabled(!model.settings.blueLight.enabled)
        if let error = model.blueLight?.error { WarningRow(text: error) }
    }
}

/// One display: brightness, blue light, mode with its filters, and for the built-in display the notch
/// and Apple's presets (mockup `SettingsDisplayBuiltIn`).
struct DisplayPageView: View {
    let model: DisplaysPageModel
    let display: ManagedDisplay

    var body: some View {
        Form {
            Section {
                PageHeader(
                    symbol: display.isBuiltIn ? "laptopcomputer" : "display",
                    color: MainWindowSection.displays.tileColor, title: display.name,
                    subtitle: display.currentMode.map(DisplayText.modeTitle) ?? "")
            }
            Section(String(localized: "Brightness", bundle: .module)) {
                LabeledContent {
                    HStack {
                        Slider(value: Binding(
                            get: { display.brightness }, set: { model.manager.setBrightness($0, for: display) }))
                            .frame(width: 220)
                            .disabled(display.brightnessUnavailable != nil)
                        Text(display.brightness, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                } label: {
                    Text("Brightness", bundle: .module)
                }
                if let error = display.brightnessError { WarningRow(text: error) }
                Toggle(isOn: Binding(
                    get: { model.blueLightOn(for: display) }, set: { model.setBlueLight($0, for: display) })) {
                    Text("Blue light filter on this display", bundle: .module)
                }
                .toggleStyle(.switch)
            }
            Section(String(localized: "Mode", bundle: .module)) { modeRows }
            if display.hasNotch {
                Section {
                    Toggle(isOn: Binding(
                        get: { model.usesNotchArea(display) }, set: { model.setUsesNotchArea($0, on: display) })) {
                        Text("Use the area beside the notch", bundle: .module)
                    }
                    .toggleStyle(.switch)
                } header: {
                    Text("Notch", bundle: .module)
                } footer: {
                    Text("Off: switches to the matching 16:10 mode and the notch area stays black.", bundle: .module)
                        .foregroundStyle(.secondary)
                }
            }
            let presets = model.presets.presets(for: display.id)
            if !presets.isEmpty {
                Section(String(localized: "Preset", bundle: .module)) {
                    Picker(selection: Binding(
                        get: { model.presets.active(for: display.id) ?? "" },
                        set: { model.activatePreset($0, on: display) })) {
                        ForEach(presets, id: \.self) { Text($0).tag($0) }
                    } label: {
                        Text("Apple display preset", bundle: .module)
                    }
                    if let error = model.presetError { WarningRow(text: error) }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(display.name)
    }

    @ViewBuilder private var modeRows: some View {
        Picker(selection: Binding(
            get: { display.currentModeID ?? -1 },
            set: { id in
                if let mode = display.modes.first(where: { $0.id == id }) { model.switchMode(to: mode, on: display) }
            })) {
            ForEach(model.modes(for: display)) { Text(DisplayText.modeTitle($0)).tag($0.id) }
            if let current = display.currentMode, !model.modes(for: display).contains(current) {
                Text(DisplayText.modeTitle(current)).tag(current.id)
            }
        } label: {
            Text("Display mode", bundle: .module)
        }
        if let error = model.switcher.error { WarningRow(text: error) }
        FilterChips(model: model, display: display)
        Toggle(isOn: Binding(get: { model.showsAll(display) }, set: { model.setShowsAll($0, for: display) })) {
            Text("Show all modes, including hidden", bundle: .module)
        }
        .toggleStyle(.switch)
    }
}

/// The filter chips of a display's mode list.
private struct FilterChips: View {
    let model: DisplaysPageModel
    let display: ManagedDisplay

    var body: some View {
        let filter = model.filter(for: display)
        // One labelled row per kind; the chips wrap instead of being cut short.
        VStack(alignment: .leading, spacing: 10) {
            Text("Filters", bundle: .module)
            Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    rowLabel(Text("Aspect ratio", bundle: .module))
                    FlowLayout {
                        ForEach(model.chipAspects(for: display), id: \.self) { aspect in
                            chip(DisplayText.aspect(aspect), on: filter.aspects.contains(aspect)) { on in
                                update { if on { $0.aspects.insert(aspect) } else { $0.aspects.remove(aspect) } }
                            }
                        }
                    }
                }
                GridRow {
                    rowLabel(Text("Refresh rate", bundle: .module))
                    FlowLayout {
                        ForEach(model.chipRefreshRates(for: display), id: \.self) { rate in
                            chip("\(rate) Hz", on: filter.refreshRates.contains(rate)) { on in
                                update { if on { $0.refreshRates.insert(rate) } else { $0.refreshRates.remove(rate) } }
                            }
                        }
                    }
                }
                GridRow {
                    rowLabel(Text("Colour and scale", bundle: .module))
                    FlowLayout {
                        ForEach(model.chipDepths(for: display), id: \.self) { depth in
                            chip("\(depth)-bit", on: filter.depths.contains(depth)) { on in
                                update { if on { $0.depths.insert(depth) } else { $0.depths.remove(depth) } }
                            }
                        }
                        chip("HiDPI", on: filter.hiDPI) { on in update { $0.hiDPI = on } }
                        chip("LoDPI", on: filter.loDPI) { on in update { $0.loDPI = on } }
                    }
                }
            }
        }
        .disabled(model.showsAll(display))
    }

    private func rowLabel(_ text: Text) -> some View {
        text.foregroundStyle(.secondary).frame(minWidth: 96, alignment: .leading).padding(.top, 3)
    }

    /// A chip: highlighted when the filter includes it; a click flips it.
    @ViewBuilder
    private func chip(_ title: String, on: Bool, set: @escaping (Bool) -> Void) -> some View {
        let button = Button { set(!on) } label: { Text(verbatim: title).fixedSize() }.controlSize(.small)
        if on { button.buttonStyle(.borderedProminent) } else { button.buttonStyle(.bordered) }
    }

    private func update(_ change: (inout ModeFilter) -> Void) {
        var filter = model.filter(for: display)
        change(&filter)
        model.setFilter(filter, for: display)
    }
}

private struct DisplaysChrome: ViewModifier {
    let model: DisplaysPageModel

    func body(content: Content) -> some View {
        content.settingsChrome(
            canGoBack: model.canGoBack, canGoForward: model.canGoForward, back: model.goBack, forward: model.goForward)
    }
}
