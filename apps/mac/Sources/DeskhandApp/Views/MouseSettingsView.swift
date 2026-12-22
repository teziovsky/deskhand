import SwiftUI
import DeskhandCore

/// The Mouse page: devices with a profile, the category defaults and connected devices without a profile.
/// A device opens its editor as a pushed page, as System Settings does.
struct MouseSettingsView: View {
    let controller: MouseController
    let tapStatus: ScrollTapStatus
    @Environment(ModulesModel.self) private var modules

    var body: some View {
        NavigationStack(path: Binding(get: { controller.path }, set: controller.navigate)) {
            Form {
                Section {
                    PageHeader(
                        symbol: MainWindowSection.mouse.symbol, color: MainWindowSection.mouse.tileColor,
                        title: MainWindowSection.mouse.title,
                        subtitle: String(localized: "Pointer and scrolling per device", bundle: .module))
                }
                ModuleSwitchSection(module: .mouse)
                Group { sections }.disabled(!modules.isEnabled(.mouse))
            }
            .formStyle(.grouped)
            .navigationTitle(MainWindowSection.mouse.title)
            .modifier(chrome)
            .navigationDestination(for: UUID.self) { id in editor(for: id).modifier(chrome) }
        }
    }

    @ViewBuilder private var sections: some View {
                if let problem {
                    Section { WarningRow(text: problem) }
                }
                Section(String(localized: "Devices", bundle: .module)) {
                    ForEach(controller.deviceRows) { row in
                        NavigationLink(value: row.id) { DeviceRowLabel(row: row, showsStatus: true) }
                    }
                }
                Section(String(localized: "Defaults", bundle: .module)) {
                    ForEach(controller.defaultRows) { row in
                        NavigationLink(value: row.id) { DeviceRowLabel(row: row, showsStatus: false) }
                    }
                }
                if !controller.devicesWithoutProfile.isEmpty {
                    Section(String(localized: "Connected devices", bundle: .module)) {
                        ForEach(controller.devicesWithoutProfile, id: \.self) { device in
                            LabeledContent(device.name) {
                                Button(String(localized: "Add profile", bundle: .module)) {
                                    controller.addProfile(for: device)
                                }
                                .disabled(!controller.isAvailable)
                            }
                        }
                    }
                }
    }

    private var chrome: Chrome { Chrome(controller: controller) }

    /// One problem at a time, most fundamental first.
    private var problem: String? {
        if !controller.isAvailable {
            return String(localized: "Mouse control is unavailable on this macOS version.", bundle: .module)
        }
        return controller.saveError ?? tapStatus.message
    }

    @ViewBuilder private func editor(for id: UUID) -> some View {
        if let profile = controller.settings.profiles.first(where: { $0.id == id }) {
            MouseProfileEditor(
                profile: profile, inheritance: ProfileInheritance(for: profile, in: controller.settings.profiles),
                enabled: controller.isAvailable, onChange: controller.update,
                testGesture: controller.testGesture, switcherShortcuts: controller.switcherShortcuts())
                .navigationTitle(profile.name)
                // The window's back/forward buttons replace the stack's own back button.
                .navigationBarBackButtonHidden(true)
        }
    }
}

private struct DeviceRowLabel: View {
    let row: DeviceRow
    let showsStatus: Bool

    var body: some View {
        HStack(spacing: 10) {
            SectionTile(symbol: row.symbol, color: .gray, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.name)
                Text(row.subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if showsStatus {
                Circle()
                    .fill(row.isConnected ? Color.green : Color.secondary.opacity(0.4))
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Back/forward driven by the Mouse page's history.
private struct Chrome: ViewModifier {
    let controller: MouseController

    func body(content: Content) -> some View {
        content.settingsChrome(
            canGoBack: controller.canGoBack, canGoForward: controller.canGoForward,
            back: controller.goBack, forward: controller.goForward)
    }
}
