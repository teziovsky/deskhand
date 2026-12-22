import AppKit
import SwiftUI
import DeskhandCore

struct ShelfSettingsView: View {
    let model: ShelfSettingsModel
    @State private var selectedApps: Set<String> = []
    @Environment(ModulesModel.self) private var modules

    var body: some View {
        Form {
            Section {
                PageHeader(
                    symbol: MainWindowSection.shelf.symbol, color: MainWindowSection.shelf.tileColor,
                    title: MainWindowSection.shelf.title,
                    subtitle: String(localized: "Keep files at hand while you drag them between apps.",
                        bundle: .module))
            }
            ModuleSwitchSection(module: .shelf)
            Group { sections }.disabled(!modules.isEnabled(.shelf))
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var sections: some View {
            Section {
                placementRows
            } header: {
                Text("Placement", bundle: .module)
            } footer: {
                Text("Hold fn while dragging to show or hide the shelf for that drag.", bundle: .module)
                    .foregroundStyle(.secondary)
            }
            Section(String(localized: "Items", bundle: .module)) { itemRows }
            Section {
                dropRows
            } header: {
                Text("Dropping", bundle: .module)
            } footer: {
                Text("The notch is on MacBooks that have one.", bundle: .module).foregroundStyle(.secondary)
            }
            Section(String(localized: "Don’t show the shelf when dragging from", bundle: .module)) { ignoredAppRows }
            Section(String(localized: "Shortcuts", bundle: .module)) { shortcutRows }
            Section(String(localized: "Contents", bundle: .module)) { contentRows }
            Section(String(localized: "Storage", bundle: .module)) { storageRow }
    }

    /// A switch for one of the shelf's behaviours.
    private func switchRow(_ title: LocalizedStringKey, _ setting: WritableKeyPath<ShelfSettings, Bool>,
                           detail: LocalizedStringKey? = nil) -> some View {
        Toggle(isOn: Binding(get: { model.placement[keyPath: setting] }, set: { model.set(setting, $0) })) {
            Text(title, bundle: .module)
            if let detail { Text(detail, bundle: .module) }
        }
        .toggleStyle(.switch)
    }

    @ViewBuilder private var itemRows: some View {
        Picker(selection: Binding(get: { model.placement.itemStyle }, set: model.setItemStyle)) {
            Text("Tiles", bundle: .module).tag(ShelfItemStyle.tiles)
            Text("List", bundle: .module).tag(ShelfItemStyle.list)
        } label: {
            Text("Show items as", bundle: .module)
        }
        .pickerStyle(.segmented)
        switchRow("Show file previews", \.showPreviews, detail: "Pictures and documents instead of file type icons.")
        switchRow("Show lock and remove buttons on hover", \.hoverControls)
        Picker(selection: Binding(get: { model.placement.dragOut }, set: { model.set(\.dragOut, $0) })) {
            Text("Like Finder", bundle: .module).tag(DragOutBehaviour.likeFinder)
            Text("Always copy", bundle: .module).tag(DragOutBehaviour.alwaysCopy)
        } label: {
            Text("Dragging a file out", bundle: .module)
            Text("Like Finder: moved on the same disk, copied to another; ⌘ moves, ⌥ copies.", bundle: .module)
        }
        switchRow("Hide the empty shelf when the pointer leaves it", \.hideEmptyOnPointerLeave)
    }

    @ViewBuilder private var dropRows: some View {
        switchRow("Drop on the menu bar icon", \.menuBarIconDrop)
        switchRow("Drop on the notch", \.notchDrop, detail: "The notch lights up while you drag.")
    }

    @ViewBuilder private var placementRows: some View {
        Picker(selection: Binding(get: { model.placement.mode }, set: model.setMode)) {
            Text("Floating", bundle: .module).tag(ShelfMode.floating)
            Text("Screen edge", bundle: .module).tag(ShelfMode.edge)
        } label: {
            Text("Shelf", bundle: .module)
        }
        .pickerStyle(.segmented)
        if model.placement.mode == .edge {
            Picker(selection: Binding(get: { model.placement.edge }, set: model.setEdge)) {
                Text("Right edge, middle", bundle: .module).tag(ShelfEdge.right)
                Text("Left edge, middle", bundle: .module).tag(ShelfEdge.left)
                Text("Bottom edge, middle", bundle: .module).tag(ShelfEdge.bottom)
            } label: {
                Text("Edge", bundle: .module)
            }
        }
        switchRow("Follow the pointer to other screens", \.followPointerScreen,
                  detail: "Off: the shelf stays on the screen with the menu bar.")
        switchRow("Dock by dragging to a screen edge", \.dockByDragging,
                  detail: "Drag the floating shelf to an edge; pull its header away to float it again.")
        Picker(selection: Binding(get: { model.placement.appearWhileDragging }, set: model.setAppearance)) {
            ForEach(DragAppearance.options(for: model.placement.mode), id: \.self) { option in
                Text(Self.title(for: option)).tag(option)
            }
        } label: {
            Text("Appear while dragging", bundle: .module)
        }
        if model.placement.mode == .floating {
            // Empty, the shelf opens by the pointer; with files it goes here.
            Picker(selection: Binding(get: { model.placement.floatingPosition }, set: model.setFloatingPosition)) {
                Text("Top right", bundle: .module).tag(FloatingPosition.topRight)
                Text("Top left", bundle: .module).tag(FloatingPosition.topLeft)
                Text("Bottom right", bundle: .module).tag(FloatingPosition.bottomRight)
                Text("Bottom left", bundle: .module).tag(FloatingPosition.bottomLeft)
                Divider()
                Text("Where I leave it", bundle: .module).tag(FloatingPosition.lastPosition)
            } label: {
                Text("Position with files", bundle: .module)
                Text("Empty, the shelf opens next to the pointer.", bundle: .module)
            }
            LabeledContent {
                HStack {
                    Picker(selection: Binding(get: { model.placement.floatingAnimation }, set: model.setAnimation)) {
                        Text("Spring pop", bundle: .module).tag(FloatingAnimation.springPop)
                        Text("Fade & rise", bundle: .module).tag(FloatingAnimation.fadeRise)
                        Text("Grow from pointer", bundle: .module).tag(FloatingAnimation.growFromPointer)
                    } label: {
                        EmptyView()
                    }
                    .labelsHidden()
                    .fixedSize()
                    Button(action: model.previewAnimation) { Text("Preview", bundle: .module) }
                }
            } label: {
                Text("Floating animation", bundle: .module)
            }
        }
    }

    private static func title(for appearance: DragAppearance) -> String {
        switch appearance {
        case .dragStart: String(localized: "As soon as a drag starts", bundle: .module)
        case .nearEdge: String(localized: "When the pointer nears the edge", bundle: .module)
        case .atPointer: String(localized: "At the pointer", bundle: .module)
        case .never: String(localized: "Never (shortcut only)", bundle: .module)
        }
    }

    @ViewBuilder private var ignoredAppRows: some View {
        List(model.placement.ignoredApps, id: \.bundleID, selection: $selectedApps) { app in
            HStack(spacing: 8) {
                AppIcon(bundleID: app.bundleID)
                Text(app.name)
            }
        }
        .frame(minHeight: 120)
        // One button group, both halves the same size.
        ControlGroup {
            Button(action: chooseApp) {
                Label { Text("Add App…", bundle: .module) } icon: { Image(systemName: "plus").frame(width: 14) }
            }
            Button {
                model.removeIgnoredApps(selectedApps)
                selectedApps = []
            } label: {
                Label { Text("Remove", bundle: .module) } icon: { Image(systemName: "minus").frame(width: 14) }
            }
            .destructiveButton()
            .disabled(selectedApps.isEmpty)
        }
        .labelStyle(.iconOnly)
        .fixedSize()
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = String(localized: "Add", bundle: .module)
        guard panel.runModal() == .OK else { return }
        panel.urls.forEach(model.addIgnoredApp)
    }

    @ViewBuilder private var shortcutRows: some View {
        LabeledContent {
            ShortcutRecorder(combo: Binding(get: { model.shortcut }, set: model.setShortcut))
        } label: {
            Text("Show or hide the shelf", bundle: .module)
        }
        if let error = model.shortcutError { WarningRow(text: error) }
        if let error = model.saveError { WarningRow(text: error) }
        LabeledContent {
            Button(action: model.openKeyboardShortcuts) { Text("Open Keyboard Shortcuts…", bundle: .module) }
        } label: {
            Text("Add selected files", bundle: .module)
            Text("Assign the key to “Add Selected Files to Shelf” in Keyboard Shortcuts › Services.", bundle: .module)
        }
    }

    @ViewBuilder private var contentRows: some View {
        LabeledContent {
            Button(action: model.showShelf) { Text("Show Shelf", bundle: .module) }
        } label: {
            Text(ShelfText.itemCount(model.shelf.contents.entries.count))
        }
        LabeledContent {
            HStack {
                Button(action: model.shelf.removeMissing) { Text("Remove Missing", bundle: .module) }
                    .destructiveButton()
                    .disabled(!model.canRemoveMissing)
                Button(action: model.shelf.clear) { Text("Clear Shelf", bundle: .module) }
                    .destructiveButton()
                    .disabled(!model.canClear)
            }
        } label: {
            Text("Locked items stay when the shelf is cleared.", bundle: .module).foregroundStyle(.secondary)
        }
        if let error = model.shelf.saveError {
            WarningRow(text: String(localized: "The shelf could not be saved: \(error)", bundle: .module))
        }
    }

    @ViewBuilder private var storageRow: some View {
        if let notice = model.loadNotice { WarningRow(text: notice) }
        LabeledContent {
            Button(action: model.revealShelfFile) { Text("Reveal", bundle: .module) }
        } label: {
            Text(ShelfStore.defaultDirectory.appendingPathComponent("shelf.json").path
                .replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(2)
        }
    }
}

/// The icon of an app by its bundle ID (a generic app icon when it is not installed).
private struct AppIcon: View {
    let bundleID: String

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let icon = url.map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSWorkspace.shared.icon(for: .application)
        Image(nsImage: icon).resizable().frame(width: 18, height: 18)
    }
}
