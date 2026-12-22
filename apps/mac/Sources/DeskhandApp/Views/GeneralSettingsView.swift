import SwiftUI
import DeskhandCore

struct GeneralSettingsView: View {
    let model: GeneralSettingsModel
    let updates: UpdatesModel

    var body: some View {
        Form {
            Section {
                PageHeader(
                    symbol: MainWindowSection.general.symbol, color: MainWindowSection.general.tileColor,
                    title: MainWindowSection.general.title, subtitle: Self.versionLine)
            }
            Section(String(localized: "Status", bundle: .module)) { accessibilityRow }
            ModulesSection()
            Section(String(localized: "Startup", bundle: .module)) {
                Toggle(isOn: Binding(get: { model.launchAtLogin }, set: model.setLaunchAtLogin)) {
                    Text("Open at login", bundle: .module)
                }
                .toggleStyle(.switch)
                if let error = model.launchError { WarningRow(text: error) }
            }
            UpdatesSection(model: updates)
            Section(String(localized: "Language", bundle: .module)) { languageRows }
            Section(String(localized: "Settings file", bundle: .module)) { settingsFileRows }
        }
        .formStyle(.grouped)
    }

    private static var versionLine: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return ["Deskhand", version].compactMap(\.self).joined(separator: " ")
    }

    @ViewBuilder private var accessibilityRow: some View {
        switch model.accessibilityStatus {
        case .active:
            LabeledContent {
                allowed(Text("Allowed · scrolling active", bundle: .module))
            } label: {
                Text("Accessibility", bundle: .module)
            }
        case .allowedButNotRunning:
            LabeledContent {
                allowed(Text("Allowed", bundle: .module))
            } label: {
                Text("Accessibility", bundle: .module)
            }
            // Only a real tap failure; "permission not granted" would contradict the Allowed row.
            if model.tapStatus.state == .notRunning(.tapCreationFailed), let message = model.tapStatus.message {
                WarningRow(text: message)
            }
        case .notAllowed:
            LabeledContent {
                HStack {
                    Text("Not allowed", bundle: .module).foregroundStyle(.orange)
                    Button(action: model.grantAccessibility) { Text("Grant Access…", bundle: .module) }
                }
            } label: {
                Text("Accessibility", bundle: .module)
            }
        }
    }

    /// The path as Finder would name it: `~` for home, "iCloud Drive" for the iCloud folder.
    static func displayPath(_ url: URL) -> String {
        let home = NSHomeDirectory()
        let iCloud = home + "/Library/Mobile Documents/com~apple~CloudDocs"
        if url.path.hasPrefix(iCloud) { return "iCloud Drive" + url.path.dropFirst(iCloud.count) }
        return url.path.replacingOccurrences(of: home, with: "~")
    }

    /// Green with a check mark: the permission is set up right, at a glance.
    private func allowed(_ text: Text) -> some View {
        Label { text } icon: { Image(systemName: "checkmark.circle.fill") }
            .foregroundStyle(.green)
    }

    @ViewBuilder private var languageRows: some View {
        Picker(selection: Binding(get: { model.language }, set: model.setLanguage)) {
            Group {
                if let name = model.systemLanguageName {
                    Text("System (\(name))", bundle: .module)
                } else {
                    Text("System", bundle: .module)
                }
            }
            .tag(AppLanguage.system)
            Text(verbatim: "English").tag(AppLanguage.english)
            Text(verbatim: "Polski").tag(AppLanguage.polish)
        } label: {
            Text("Language", bundle: .module)
        }
        if model.restartNeeded {
            LabeledContent {
                Button(action: model.restart) { Text("Restart Now", bundle: .module) }
            } label: {
                Text("The language change applies after restart.", bundle: .module)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var settingsFileRows: some View {
        LabeledContent {
            HStack {
                Button(action: model.revealSettingsFile) { Text("Reveal", bundle: .module) }
                Button(action: model.reload) { Text("Reload", bundle: .module) }
            }
        } label: {
            Text(Self.displayPath(model.settingsFileURL))
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(2)
        }
        LabeledContent {
            HStack {
                if model.customFolder != nil {
                    Button(action: model.useDefaultLocation) { Text("Use Default", bundle: .module) }
                }
                Button(action: model.changeLocation) { Text("Change Location…", bundle: .module) }
            }
        } label: {
            Text("Location", bundle: .module)
            Text("Keep the file in iCloud Drive to restore the settings after a reinstall.", bundle: .module)
        }
        if let notice = model.launchNotice {
            WarningRow(text: notice) {
                Button(action: model.dismissLaunchNotice) { Text("Dismiss", bundle: .module) }
            }
        }
        if let error = model.saveError { WarningRow(text: error) }
        if let error = model.reloadError { WarningRow(text: error) }
    }
}
