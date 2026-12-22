import AppKit
import SwiftUI
import DeskhandCore

/// The Window Switcher page (mockup `SettingsSwitcher`); a shortcut opens its own page.
struct SwitcherSettingsView: View {
    let model: SwitcherSettingsModel
    let screenRecording: ScreenRecordingPermission
    @Environment(ModulesModel.self) private var modules

    var body: some View {
        NavigationStack(path: Binding(get: { model.path }, set: model.navigate)) {
            Form {
                Section {
                    PageHeader(
                        symbol: MainWindowSection.switcher.symbol, color: MainWindowSection.switcher.tileColor,
                        title: MainWindowSection.switcher.title,
                        subtitle: String(
                            localized: "Switch between windows, desktop by desktop, instead of between apps.",
                            bundle: .module))
                }
                ModuleSwitchSection(module: .switcher)
                Group { sections }.disabled(!modules.isEnabled(.switcher))
            }
            .formStyle(.grouped)
            .navigationTitle(MainWindowSection.switcher.title)
            .modifier(SwitcherChrome(model: model))
            .navigationDestination(for: UUID.self) { id in
                if let shortcut = model.settings.shortcuts.first(where: { $0.id == id }) {
                    SwitcherShortcutEditor(model: model, shortcut: shortcut)
                        .navigationBarBackButtonHidden(true)
                        .modifier(SwitcherChrome(model: model))
                }
            }
        }
        .onAppear(perform: screenRecording.check)
    }

    @ViewBuilder private var sections: some View {
        if let error = model.registrationError ?? model.saveError {
            Section { WarningRow(text: error) }
        }
        Section {
            ForEach(model.settings.shortcuts) { shortcut in
                NavigationLink(value: shortcut.id) { ShortcutSummaryRow(shortcut: shortcut) }
            }
            Button {
                model.navigate(to: [model.addShortcut()])
            } label: {
                Text("Add Shortcut…", bundle: .module)
            }
            .buttonStyle(.link)
        } header: {
            Text("Shortcuts", bundle: .module)
        } footer: {
            Text("⇧ with any shortcut goes backwards.", bundle: .module).foregroundStyle(.secondary)
        }
        Section(String(localized: "Apps", bundle: .module)) { appRows }
        Section(String(localized: "Behaviour", bundle: .module)) { behaviourRows }
        Section(String(localized: "Permissions", bundle: .module)) { permissionRow }
    }

    @ViewBuilder private var appRows: some View {
        Toggle(isOn: Binding(get: { model.settings.showWindowlessApps }, set: model.setShowWindowlessApps)) {
            Text("Show apps with no open windows", bundle: .module)
            Text("Apps not listed below", bundle: .module)
        }
        .toggleStyle(.switch)
        ForEach(model.settings.appRules, id: \.bundleID) { rule in
            LabeledContent {
                HStack(spacing: 8) {
                    Picker(selection: Binding(get: { rule.mode }, set: { mode in
                        model.setRule(AppRule(bundleID: rule.bundleID, name: rule.name, mode: mode))
                    })) {
                        Text("Hide when it has no windows", bundle: .module).tag(AppRule.Mode.hideWhenNoWindows)
                        Text("Always hide", bundle: .module).tag(AppRule.Mode.alwaysHide)
                    } label: {
                        EmptyView()
                    }
                    .labelsHidden()
                    .fixedSize()
                    Button { model.removeRule(bundleID: rule.bundleID) } label: {
                        Label { Text("Remove", bundle: .module) } icon: { Image(systemName: "minus.circle.fill") }
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .destructiveButton()
                    .help(Text("Remove", bundle: .module))
                }
            } label: {
                Label {
                    Text(verbatim: rule.name)
                } icon: {
                    Image(nsImage: Self.icon(rule.bundleID)).resizable().frame(width: 20, height: 20)
                }
            }
            .contextMenu {
                Button(role: .destructive) { model.removeRule(bundleID: rule.bundleID) } label: {
                    Text("Remove", bundle: .module)
                }
            }
        }
        Button { pickApp() } label: { Text("Add App…", bundle: .module) }
            .buttonStyle(.link)
    }

    @ViewBuilder private var behaviourRows: some View {
        Toggle(isOn: Binding(get: { model.settings.quickSwitch }, set: model.setQuickSwitch)) {
            Text("Quick press switches straight away", bundle: .module)
            Text("A tap of ⌘⇥ goes to the previous window without showing the list", bundle: .module)
        }
        .toggleStyle(.switch)
        Picker(selection: Binding(get: { model.settings.showOn }, set: model.setShowOn)) {
            Text("Screen with the pointer", bundle: .module).tag(SwitcherSettings.ShowOn.pointerScreen)
            Text("Screen with the active window", bundle: .module).tag(SwitcherSettings.ShowOn.activeWindowScreen)
            Text("Main screen", bundle: .module).tag(SwitcherSettings.ShowOn.mainScreen)
        } label: {
            Text("Show on", bundle: .module)
        }
        LabeledContent {
            Circle().fill(AeroSpaceSource.isRunning ? .green : .secondary).frame(width: 8, height: 8)
        } label: {
            Text("Windows from AeroSpace", bundle: .module)
            Text(AeroSpaceSource.isRunning
                ? "Running. When it quits, macOS Spaces are used instead."
                : "Not running: windows come from macOS Spaces.", bundle: .module)
        }
        LabeledContent {
            TextField(
                String(localized: "Focus command", bundle: .module),
                text: Binding(get: { model.settings.aerospaceFocusCommand ?? "" }, set: model.setFocusCommand),
                prompt: Text(verbatim: SwitcherSettings.defaultFocusCommand))
                .labelsHidden()
                .font(.system(.body, design: .monospaced))
        } label: {
            Text("Focus command", bundle: .module)
            Text("For a window on another workspace; {id} is the window", bundle: .module)
        }
    }

    @ViewBuilder private var permissionRow: some View {
        if screenRecording.granted {
            LabeledContent {
                Label { Text("Allowed", bundle: .module) } icon: { Image(systemName: "checkmark.circle.fill") }
                    .foregroundStyle(.green)
            } label: {
                Text("Screen Recording", bundle: .module)
            }
        } else {
            LabeledContent {
                Button { model.requestScreenRecording() } label: { Text("Allow…", bundle: .module) }
            } label: {
                Label {
                    Text("Screen Recording", bundle: .module)
                    Text("Needed for thumbnails. Until then they show app icons.", bundle: .module)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
        }
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        panel.urls.forEach(model.addApp)
    }

    static func icon(_ bundleID: String) -> NSImage {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .application)
    }
}

/// `⌘⇥  Visible desktops / All screens · List`.
private struct ShortcutSummaryRow: View {
    let shortcut: SwitcherShortcut

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: shortcut.name)
                Text(verbatim: Self.summary(shortcut)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let combo = shortcut.combo {
                KeyCaps(combo: combo)
            } else {
                Text(verbatim: "—").foregroundStyle(.tertiary)
            }
        }
    }

    static func summary(_ shortcut: SwitcherShortcut) -> String {
        var parts: [String] = []
        if shortcut.apps == .activeApp { parts.append(String(localized: "Active app", bundle: .module)) }
        parts.append(shortcut.desktops == .all
            ? String(localized: "All desktops", bundle: .module)
            : String(localized: "Visible desktops", bundle: .module))
        parts.append(shortcut.view == .thumbnails
            ? String(localized: "Thumbnails", bundle: .module)
            : String(localized: "List", bundle: .module))
        return parts.joined(separator: " · ")
    }
}

private struct SwitcherChrome: ViewModifier {
    let model: SwitcherSettingsModel

    func body(content: Content) -> some View {
        content.settingsChrome(
            canGoBack: !model.path.isEmpty, canGoForward: false, back: model.goBack, forward: {})
    }
}
