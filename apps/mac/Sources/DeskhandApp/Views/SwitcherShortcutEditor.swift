import AppKit
import SwiftUI
import DeskhandCore

/// One switcher shortcut (mockup `SettingsSwitcherShortcut`).
struct SwitcherShortcutEditor: View {
    let model: SwitcherSettingsModel
    let shortcut: SwitcherShortcut
    @State private var conflict: String?

    var body: some View {
        Form {
            Section {
                PageHeader(
                    symbol: MainWindowSection.switcher.symbol, color: MainWindowSection.switcher.tileColor,
                    title: shortcut.name, subtitle: shortcut.combo?.displayString ?? "")
            }
            Section(String(localized: "Shortcut", bundle: .module)) {
                TextField(text: binding(\.name)) { Text("Name", bundle: .module) }
                LabeledContent {
                    ShortcutRecorder(combo: Binding(get: { shortcut.combo }, set: setCombo),
                                     onRecordingChanged: model.setRecording)
                } label: {
                    Text("Shortcut", bundle: .module)
                    Text("Hold the modifiers and press the key again to move", bundle: .module)
                }
                if let conflict { WarningRow(text: conflict) }
            }
            ExceptionSection(model: model, shortcut: shortcut)
            Section(String(localized: "Which windows", bundle: .module)) {
                Picker(selection: binding(\.desktops)) {
                    Text("Visible", bundle: .module).tag(SwitcherShortcut.DesktopScope.visible)
                    Text("All", bundle: .module).tag(SwitcherShortcut.DesktopScope.all)
                } label: { Text("Desktops", bundle: .module) }
                    .pickerStyle(.segmented)
                Picker(selection: binding(\.screens)) {
                    Text("All screens", bundle: .module).tag(SwitcherShortcut.ScreenScope.all)
                    Text("Screen with the pointer", bundle: .module).tag(SwitcherShortcut.ScreenScope.pointer)
                    Text("Screen with the active window", bundle: .module)
                        .tag(SwitcherShortcut.ScreenScope.activeWindow)
                } label: { Text("Screens", bundle: .module) }
                Picker(selection: binding(\.apps)) {
                    Text("All", bundle: .module).tag(SwitcherShortcut.AppScope.all)
                    Text("Active app only", bundle: .module).tag(SwitcherShortcut.AppScope.activeApp)
                } label: { Text("Apps", bundle: .module) }
                    .pickerStyle(.segmented)
                placementPicker(String(localized: "Minimized windows", bundle: .module), \.minimized)
                placementPicker(String(localized: "Windows of hidden apps", bundle: .module), \.hiddenApps)
            }
            Section(String(localized: "Look", bundle: .module)) {
                Picker(selection: binding(\.view)) {
                    Text("List", bundle: .module).tag(SwitcherShortcut.View.list)
                    Text("Thumbnails", bundle: .module).tag(SwitcherShortcut.View.thumbnails)
                } label: { Text("View", bundle: .module) }
                    .pickerStyle(.segmented)
                Picker(selection: binding(\.order)) {
                    Text("Recently used", bundle: .module).tag(SwitcherShortcut.Order.recent)
                    Text("By app", bundle: .module).tag(SwitcherShortcut.Order.byApp)
                    Text("By desktop", bundle: .module).tag(SwitcherShortcut.Order.byDesktop)
                } label: { Text("Order", bundle: .module) }
                Toggle(isOn: binding(\.showDesktopNumber)) { Text("Desktop number on each window", bundle: .module) }
                    .toggleStyle(.switch)
                Toggle(isOn: binding(\.foldTabs)) {
                    Text("Fold tabs into one window", bundle: .module)
                    Text("Native macOS tabs (e.g. Ghostty) show once, with a tab count", bundle: .module)
                }
                .toggleStyle(.switch)
            }
            Section {
                HStack {
                    Spacer()
                    Button(role: .destructive) { model.delete(shortcut.id) } label: {
                        Text("Delete Shortcut", bundle: .module)
                    }
                    .destructiveButton()
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(shortcut.name)
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<SwitcherShortcut, Value>) -> Binding<Value> {
        Binding(get: { shortcut[keyPath: keyPath] }, set: { value in
            var copy = shortcut
            copy[keyPath: keyPath] = value
            model.update(copy)
        })
    }

    private func setCombo(_ combo: KeyCombo?) {
        if let combo, let message = model.conflict(for: combo, excluding: shortcut.id) {
            conflict = message
            return
        }
        conflict = nil
        var copy = shortcut
        copy.combo = combo
        model.update(copy)
    }

    private func placementPicker(
        _ title: String, _ keyPath: WritableKeyPath<SwitcherShortcut, SwitcherShortcut.Placement>
    ) -> some View {
        Picker(selection: binding(keyPath)) {
            Text("Show at the end", bundle: .module).tag(SwitcherShortcut.Placement.atEnd)
            Text("Show in order", bundle: .module).tag(SwitcherShortcut.Placement.inOrder)
            Text("Hide", bundle: .module).tag(SwitcherShortcut.Placement.hide)
        } label: {
            Text(verbatim: title)
        }
    }
}

/// Apps that keep this shortcut for themselves, and the shortcut the switcher uses while one is in front.
private struct ExceptionSection: View {
    let model: SwitcherSettingsModel
    let shortcut: SwitcherShortcut
    @State private var conflict: String?

    var body: some View {
        Section {
            ForEach(shortcut.exceptionApps, id: \.bundleID) { app in
                HStack(spacing: 10) {
                    Image(nsImage: SwitcherSettingsView.icon(app.bundleID)).resizable().frame(width: 20, height: 20)
                    Text(verbatim: app.name)
                    Spacer()
                    Button {
                        model.removeExceptionApp(app.bundleID, from: shortcut.id)
                    } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(Text("Remove from exceptions", bundle: .module))
                    .accessibilityLabel(Text("Remove from exceptions", bundle: .module))
                }
            }
            Button(action: pickApps) { Text("Add App…", bundle: .module) }
                .buttonStyle(.link)
            if !shortcut.exceptionApps.isEmpty {
                LabeledContent {
                    ShortcutRecorder(
                        combo: Binding(get: { shortcut.exceptionCombo }, set: { combo in
                            conflict = model.setExceptionCombo(combo, for: shortcut.id)
                        }),
                        onRecordingChanged: model.setRecording)
                } label: {
                    Text("Shortcut in these apps", bundle: .module)
                    Text("Opens this list while one of the apps above is in front", bundle: .module)
                }
                if let conflict { WarningRow(text: conflict) }
            }
        } header: {
            Text("Exceptions", bundle: .module)
        } footer: {
            Text(footer).foregroundStyle(.secondary)
        }
    }

    private var footer: String {
        let own = shortcut.combo?.displayString ?? "—"
        guard !shortcut.exceptionApps.isEmpty else {
            return String(localized: "Apps added here keep \(own) for themselves.", bundle: .module)
        }
        guard let other = shortcut.exceptionCombo?.displayString else {
            return String(
                localized: "In these apps \(own) goes to the app and nothing opens this list.", bundle: .module)
        }
        return String(localized: "In these apps \(own) goes to the app and \(other) opens this list.", bundle: .module)
    }

    private func pickApps() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        model.addExceptionApps(panel.urls, to: shortcut.id)
    }
}
