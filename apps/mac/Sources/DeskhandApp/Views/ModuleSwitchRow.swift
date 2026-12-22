import SwiftUI
import DeskhandCore

extension AppModule {
    var section: MainWindowSection {
        switch self {
        case .mouse: .mouse
        case .displays: .displays
        case .shelf: .shelf
        case .switcher: .switcher
        case .layouts: .layouts
        }
    }

    /// One line on what the module does (General › Modules, mockup `ModuleToggles`).
    var summary: String {
        switch self {
        case .mouse: String(localized: "Scrolling, pointer and trackpad gestures", bundle: .module)
        case .displays: String(localized: "Brightness, modes, blue light filter", bundle: .module)
        case .shelf: String(localized: "A place to park files and text while you drag", bundle: .module)
        case .switcher: String(localized: "⌘⇥, ⌘⌥⇥ and ⌘` are handled here", bundle: .module)
        case .layouts: String(localized: "Put app windows back in place with one shortcut", bundle: .module)
        }
    }

    /// Under a page's switch while the module is off.
    var offNote: String {
        switch self {
        case .mouse:
            String(localized: """
                Off: devices keep their macOS settings and trackpad gestures do nothing. Your profiles \
                stay as they are.
                """, bundle: .module)
        case .displays:
            String(localized: """
                Off: brightness keys go back to macOS, the blue light filter stops and displays leave the \
                menu. Your settings stay as they are.
                """, bundle: .module)
        case .shelf:
            String(localized: """
                Off: no panel, no shortcut, no screen edge, no drops on the menu bar icon or the notch. \
                Your items and the settings below stay as they are.
                """, bundle: .module)
        case .switcher:
            String(localized: """
                Off: ⌘⇥ and ⌘` go back to macOS and swipes that open the switcher do nothing. Your \
                shortcuts and rules stay as they are.
                """, bundle: .module)
        case .layouts:
            String(localized: """
                Off: layout shortcuts go back to macOS and layouts leave the menu. Your layouts stay as \
                they are.
                """, bundle: .module)
        }
    }
}

/// The first section of a module's page: its on/off switch (mockup `ModuleToggles`, right).
struct ModuleSwitchSection: View {
    let module: AppModule
    @Environment(ModulesModel.self) private var modules

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { modules.isEnabled(module) }, set: { modules.setEnabled(module, $0) })) {
                Text(module.section.title)
            }
            .toggleStyle(.switch)
            if let error = modules.saveError { WarningRow(text: error) }
        } footer: {
            if !modules.isEnabled(module) {
                Text(module.offNote).foregroundStyle(.secondary)
            }
        }
    }
}

/// General › Modules: every module with its switch (mockup `ModuleToggles`, left).
struct ModulesSection: View {
    @Environment(ModulesModel.self) private var modules

    var body: some View {
        Section {
            ForEach(modules.available, id: \.self) { module in
                let on = modules.isEnabled(module)
                Toggle(isOn: Binding(get: { on }, set: { modules.setEnabled(module, $0) })) {
                    HStack(spacing: 10) {
                        SectionTile(symbol: module.section.symbol, color: module.section.tileColor)
                            .opacity(on ? 1 : 0.45)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(module.section.title)
                            Text(on ? module.summary : String(localized: "Off · settings kept", bundle: .module))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .toggleStyle(.switch)
            }
            if let error = modules.saveError { WarningRow(text: error) }
        } header: {
            Text("Modules", bundle: .module)
        } footer: {
            Text("""
                A module that is off stops completely: devices get their macOS values back, its shortcuts go \
                back to macOS, and its items leave the menu bar menu. Turning it on again picks up the same \
                settings.
                """, bundle: .module)
                .foregroundStyle(.secondary)
        }
    }
}
