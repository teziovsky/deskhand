import AppKit
import SwiftUI
import DeskhandCore

/// The Layouts page: the shared sets of displays and the list; a layout opens its own page (mockup C of
/// `layouts-redesign`).
struct LayoutsSettingsView: View {
    @Bindable var model: LayoutsSettingsModel
    @Environment(ModulesModel.self) private var modules

    var body: some View {
        NavigationStack(path: Binding(get: { model.path }, set: model.navigate)) {
            Form {
                Section {
                    PageHeader(
                        symbol: MainWindowSection.layouts.symbol, color: MainWindowSection.layouts.tileColor,
                        title: MainWindowSection.layouts.title,
                        subtitle: String(
                            localized: "Arrange your windows once, capture them, and put them back with one shortcut.",
                            bundle: .module))
                }
                ModuleSwitchSection(module: .layouts)
                Group { sections }.disabled(!modules.isEnabled(.layouts))
            }
            .formStyle(.grouped)
            .navigationTitle(MainWindowSection.layouts.title)
            .modifier(LayoutsChrome(model: model))
            .navigationDestination(for: UUID.self) { id in
                if let layout = model.settings.layouts.first(where: { $0.id == id }) {
                    LayoutPage(model: model, layout: layout)
                        .navigationBarBackButtonHidden(true)
                        .modifier(LayoutsChrome(model: model))
                }
            }
        }
        .task { await model.appeared() }
    }

    @ViewBuilder private var sections: some View {
        if let error = model.registrationError ?? model.saveError {
            Section { WarningRow(text: error) }
        }
        DisplaySetsSection(model: model)
        Section {
            ForEach(model.settings.layouts) { layout in
                NavigationLink(value: layout.id) { LayoutSummaryRow(model: model, layout: layout) }
            }
            Button {
                model.addLayout()
            } label: {
                Text("Add Layout…", bundle: .module)
            }
            .buttonStyle(.link)
        } header: {
            Text("Layouts", bundle: .module)
        } footer: {
            Text("""
                Put your windows where you want them, then add a layout and capture them. Each layout has \
                its own shortcut and one variant per set of displays.
                """, bundle: .module)
                .foregroundStyle(.secondary)
        }
    }
}

/// The sets of displays every layout has a variant for (mockup `layouts-display-sets`).
private struct DisplaySetsSection: View {
    let model: LayoutsSettingsModel
    @State private var removing: [LayoutDisplay]?

    var body: some View {
        Section {
            ForEach(model.settings.displaySets, id: \.self) { displays in
                row(displays)
            }
            VStack(alignment: .leading, spacing: 2) {
                Button {
                    model.addConnectedDisplays()
                } label: {
                    Text("Add Connected Displays", bundle: .module)
                }
                .buttonStyle(.link)
                .disabled(!model.canAddConnectedDisplays)
                Text(model.canAddConnectedDisplays
                     ? String(localized: "Connected now: \(model.current.title).", bundle: .module)
                     : String(localized: """
                        \(model.current.title) is already on the list. Connect other displays to add their set.
                        """, bundle: .module))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Display sets", bundle: .module)
        } footer: {
            Text("Every layout has one variant per set. Removing a set removes its variant from every layout.",
                 bundle: .module)
                .foregroundStyle(.secondary)
        }
        .confirmationDialog(
            Text("Remove “\(removingTitle)”?", bundle: .module),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
        ) {
            Button(role: .destructive) {
                if let removing { model.removeSet(removing) }
                removing = nil
            } label: {
                Text("Remove", bundle: .module)
            }
        } message: {
            Text("Layouts that lose their variant for these displays: \(removingCount).", bundle: .module)
        }
    }

    private var removingTitle: String { removing.map(CurrentDisplays.title) ?? "" }
    private var removingCount: Int { removing.map(model.settings.layoutCount) ?? 0 }

    private func row(_ displays: [LayoutDisplay]) -> some View {
        HStack(spacing: 10) {
            Image(systemName: displays.count > 1 ? "display.2" : "display")
                .foregroundStyle(.secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(verbatim: CurrentDisplays.title(displays))
                    if model.isNow(displays) { NowBadge() }
                }
                let count = model.settings.layoutCount(for: displays)
                Text("Set up in \(count) of \(model.settings.layouts.count) layouts", bundle: .module)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                removing = displays
            } label: {
                Image(systemName: "minus.circle.fill").font(.system(size: 15)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(Text("Remove this set", bundle: .module))
            .accessibilityLabel(Text("Remove this set", bundle: .module))
        }
    }
}

/// "NOW": the set of displays connected at the moment.
private struct NowBadge: View {
    var body: some View {
        Text("NOW", bundle: .module)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Color.green.opacity(0.25), in: .capsule)
    }
}

/// A row of the list: name, which sets of displays it is set up for, and its shortcut.
private struct LayoutSummaryRow: View {
    let model: LayoutsSettingsModel
    let layout: WindowLayout

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(layout.name.isEmpty ? String(localized: "Untitled", bundle: .module) : layout.name)
                if model.tabs.isEmpty {
                    Text("No variants yet", bundle: .module).font(.caption).foregroundStyle(.secondary)
                } else {
                    FlowLayout(spacing: 10) {
                        ForEach(model.tabs, id: \.self) { displays in
                            SetMark(
                                title: CurrentDisplays.title(displays), isSetUp: layout.variant(for: displays) != nil)
                        }
                    }
                }
            }
            Spacer()
            if let combo = layout.combo {
                KeyCaps(combo: combo)
            } else {
                Text("No shortcut", bundle: .module).foregroundStyle(.tertiary)
            }
        }
    }
}

/// A set with a filled dot when the layout is set up for it, a ring when not.
private struct SetMark: View {
    let title: String
    let isSetUp: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: isSetUp ? "circle.fill" : "circle")
                .font(.system(size: 7))
                .foregroundStyle(isSetUp ? Color.accentColor : Color.secondary)
            Text(verbatim: isSetUp ? title : title + " · " + String(localized: "not set up", bundle: .module))
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// One layout's own page.
private struct LayoutPage: View {
    let model: LayoutsSettingsModel
    let layout: WindowLayout
    @Environment(ModulesModel.self) private var modules

    var body: some View {
        Form {
            LayoutDetailSections(model: model, layout: layout)
        }
        .formStyle(.grouped)
        .disabled(!modules.isEnabled(.layouts))
        .navigationTitle(layout.name)
        // On the pushed page, not around the stack: there SwiftUI did not present it while this page was shown
        // (it came up only after leaving the Layouts tab and coming back).
        .sheet(item: Binding(get: { model.capture }, set: { model.capture = $0 })) { _ in
            LayoutCaptureSheet(model: model)
        }
    }
}

private struct LayoutsChrome: ViewModifier {
    let model: LayoutsSettingsModel

    func body(content: Content) -> some View {
        content.settingsChrome(
            canGoBack: !model.path.isEmpty, canGoForward: false, back: model.goBack, forward: {})
    }
}

/// The layout's page (mockup C of `layouts-redesign`): name, shortcut and Arrange Now; the sets of displays as
/// cards; the places as a matrix of apps and workspaces; what happens to other windows.
private struct LayoutDetailSections: View {
    let model: LayoutsSettingsModel
    let layout: WindowLayout
    @State private var confirmDelete = false
    @State private var confirmClear = false
    @AppStorage("layoutsShowRunningApps") private var showRunning = true
    @AppStorage("layoutsSortByName") private var sortByName = false

    var body: some View {
        Section {
            LayoutHeader(model: model, layout: layout, confirmDelete: $confirmDelete)
            if let error = model.comboError { WarningRow(text: error) }
        }
        .confirmationDialog(
            Text("Delete “\(layout.name)”?", bundle: .module), isPresented: $confirmDelete
        ) {
            Button(role: .destructive) { model.delete(layout.id) } label: { Text("Delete", bundle: .module) }
        }
        Section {
            DisplaySetCards(model: model, layout: layout)
        } header: {
            Text("Displays", bundle: .module)
        } footer: {
            Text("Each set of displays has its own places.", bundle: .module).foregroundStyle(.secondary)
        }
        Section {
            if model.variant == nil {
                PlacesEmptyState(model: model, layout: layout)
            } else {
                toolbar
                LayoutMatrixView(model: model, showRunning: showRunning, sortByName: sortByName)
                HStack {
                    Button(action: pickApp) { Text("Add Other App…", bundle: .module) }
                        .buttonStyle(.link)
                    Spacer()
                    Text("On a row: ← → move it, Space opens if closed, Return its place, Delete removes it",
                         bundle: .module)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        } header: {
            Text("Places", bundle: .module)
        } footer: {
            if model.variant != nil {
                Text("""
                    Click a cell to put the app on that workspace, then click it again to choose its place. \
                    “Any” keeps the workspace its window is on.
                    """, bundle: .module)
                    .foregroundStyle(.secondary)
            }
        }
        .confirmationDialog(
            Text("Clear the places for \(setTitle)?", bundle: .module), isPresented: $confirmClear
        ) {
            Button(role: .destructive) { model.clearVariant() } label: { Text("Clear", bundle: .module) }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(
            for: NSWorkspace.didLaunchApplicationNotification)) { _ in model.refreshRunningApps() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(
            for: NSWorkspace.didTerminateApplicationNotification)) { _ in model.refreshRunningApps() }
        Section {
            Picker(selection: Binding(get: { layout.others }, set: model.setOthers)) {
                Text("Leave where they are", bundle: .module).tag(WindowLayout.OthersPolicy.leave)
                Text("Minimize", bundle: .module).tag(WindowLayout.OthersPolicy.minimize)
                Text("Hide the app", bundle: .module).tag(WindowLayout.OthersPolicy.hide)
            } label: {
                Text("Windows of apps not in this layout", bundle: .module)
            }
            Picker(selection: Binding(get: { layout.fallback }, set: model.setFallback)) {
                Text("Use the closest variant (same count)", bundle: .module).tag(WindowLayout.Fallback.closest)
                Text("Do nothing and tell me", bundle: .module).tag(WindowLayout.Fallback.none)
            } label: {
                Text("No variant for the connected displays", bundle: .module)
            }
        } header: {
            Text("When arranging", bundle: .module)
        }
    }

    private var setTitle: String { model.selectedDisplays.map(CurrentDisplays.title) ?? "" }

    /// View options on the left, how to fill the set on the right.
    private var toolbar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Toggle(isOn: $showRunning) { Text("Running apps", bundle: .module) }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                Text("Running apps", bundle: .module)
            }
            .help(Text("Show the running apps that are not in this layout", bundle: .module))
            Picker(selection: $sortByName) {
                Text("By workspace", bundle: .module).tag(false)
                Text("By name", bundle: .module).tag(true)
            } label: {
                Text("Sort", bundle: .module)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Spacer()
            if model.isCapturing { ProgressView().controlSize(.small) }
            FillMenu(model: model, confirmClear: $confirmClear)
        }
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier else { return }
        let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent
        model.addApp(bundleID: bundleID, name: name)
    }
}

/// The name as the page's title, the shortcut under it; Arrange Now and "•••" (Delete Layout…) on the right.
private struct LayoutHeader: View {
    let model: LayoutsSettingsModel
    let layout: WindowLayout
    @Binding var confirmDelete: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                TextField(
                    String(localized: "Name", bundle: .module),
                    text: Binding(get: { layout.name }, set: { model.rename(layout.id, to: $0) }))
                    .textFieldStyle(.plain)
                    .labelsHidden()
                    .font(.title2.weight(.semibold))
                HStack(spacing: 8) {
                    Text("Shortcut", bundle: .module).foregroundStyle(.secondary)
                    ShortcutRecorder(
                        combo: Binding(get: { layout.combo }, set: { model.setCombo(layout.id, $0) }),
                        onRecordingChanged: model.setRecording)
                        .fixedSize()
                }
                Text("Uses the variant for the displays connected when you press it", bundle: .module)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            BusyButton(busy: model.isArranging) {
                Task { await model.arrangeNow() }
            } label: {
                Text("Arrange Now", bundle: .module)
            }
            .buttonStyle(.borderedProminent)
            .disabled(layout.variants.isEmpty)
            // A plain bordered button with its own menu: a SwiftUI Menu here was either 13 pt tall (an image label)
            // or lost its dots (an image inside its title).
            Button(action: showMore) {
                Text(Image(systemName: "ellipsis"))
            }
            .buttonStyle(.bordered)
            .help(Text("More", bundle: .module))
            .accessibilityLabel(Text("More", bundle: .module))
        }
        .padding(.vertical, 4)
    }

    /// The "•••" menu under the pointer, as AppKit draws menus. `popUp` returns once the menu closes, so the
    /// target lives long enough.
    private func showMore() {
        let target = MenuTarget { confirmDelete = true }
        let menu = NSMenu()
        let item = NSMenuItem(
            title: String(localized: "Delete Layout…", bundle: .module), action: #selector(MenuTarget.run),
            keyEquivalent: "")
        item.target = target
        menu.addItem(item)
        guard let event = NSApp.currentEvent, let view = event.window?.contentView else { return }
        menu.popUp(positioning: nil, at: view.convert(event.locationInWindow, from: nil), in: view)
        withExtendedLifetime(target) {}
    }
}

/// Runs a closure for a menu item.
private final class MenuTarget: NSObject {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) { self.handler = handler }

    @objc func run() { handler() }
}

/// One card per set of displays: how the displays stand, their names, connected now, how many apps.
private struct DisplaySetCards: View {
    let model: LayoutsSettingsModel
    let layout: WindowLayout

    var body: some View {
        let tabs = model.tabs
        if tabs.isEmpty {
            Text("Connect a display to set up this layout.", bundle: .module).foregroundStyle(.secondary)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 8)], spacing: 8) {
                ForEach(tabs.indices, id: \.self) { index in
                    SetCard(
                        displays: model.order(of: tabs[index]), isSelected: model.selectedSet == index,
                        isNow: model.isNow(tabs[index]),
                        apps: layout.variant(for: tabs[index])?.placements.count
                    ) {
                        model.selectSet(index)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }
}

private struct SetCard: View {
    let displays: [LayoutDisplay]
    let isSelected: Bool
    let isNow: Bool
    let apps: Int?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                glyph
                Text(verbatim: CurrentDisplays.title(displays))
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 8) {
                    if isNow {
                        HStack(spacing: 4) {
                            Circle().fill(.green).frame(width: 7, height: 7)
                            Text("Connected", bundle: .module).foregroundStyle(.primary)
                        }
                    }
                    if let apps {
                        Text("Apps: \(apps)", bundle: .module)
                    } else {
                        Text("No places yet", bundle: .module)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(hovering ? 0.07 : 0.04),
                in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 1.5))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The displays from the left, drawn to scale (the tallest 14 pt).
    private var glyph: some View {
        let tallest = displays.map(\.height).max() ?? 1
        let scale = 14 / max(tallest, 1)
        return HStack(alignment: .bottom, spacing: 3) {
            ForEach(displays.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2)
                    .strokeBorder(isSelected ? Color.accentColor : Color.secondary, lineWidth: 1.3)
                    .frame(
                        width: max(displays[index].width * scale, 10), height: max(displays[index].height * scale, 7))
            }
        }
        .frame(height: 14, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

/// "Fill From": capture the windows (only for the connected displays), copy another variant, clear.
private struct FillMenu: View {
    let model: LayoutsSettingsModel
    @Binding var confirmClear: Bool

    var body: some View {
        let sources = model.copySources
        Menu {
            Button {
                Task { await model.startCapture() }
            } label: {
                Text("Capture Current Windows…", bundle: .module)
            }
            .disabled(!model.canCapture || model.isCapturing)
            CopyMenuItems(model: model, sources: sources)
            Divider()
            Button(role: .destructive) {
                confirmClear = true
            } label: {
                Text("Clear All Places…", bundle: .module)
            }
            .disabled(model.variant?.placements.isEmpty != false)
        } label: {
            Text("Fill From", bundle: .module)
        }
        .fixedSize()
    }
}

/// "Copy from" sections of a menu: the same displays first, then the others.
private struct CopyMenuItems: View {
    let model: LayoutsSettingsModel
    let sources: [LayoutsSettingsModel.CopySource]

    var body: some View {
        let same = sources.filter(\.sameDisplays)
        let other = sources.filter { !$0.sameDisplays }
        if !same.isEmpty {
            Section { items(same) } header: { Text("Copy from the same displays", bundle: .module) }
        }
        if !other.isEmpty {
            Section { items(other) } header: {
                Text("Copy from other displays (apps without their display go to the first one)", bundle: .module)
            }
        }
    }

    private func items(_ sources: [LayoutsSettingsModel.CopySource]) -> some View {
        ForEach(sources) { source in
            Button {
                model.copy(from: source)
            } label: {
                Text(verbatim: "\(source.layoutName) — \(source.setTitle)")
                Text("Apps: \(source.appCount)", bundle: .module)
            }
        }
    }
}

/// A set the layout has no places for: capture, copy or start empty.
private struct PlacesEmptyState: View {
    let model: LayoutsSettingsModel
    let layout: WindowLayout

    private var title: String { model.selectedDisplays.map(CurrentDisplays.title) ?? "" }

    var body: some View {
        VStack(spacing: 4) {
            Text("No places for \(title) yet", bundle: .module).fontWeight(.semibold)
            Text(layout.fallback == .closest
                 ? String(localized: "Until then the shortcut uses the closest variant on these displays.",
                          bundle: .module)
                 : String(localized: "Until then the shortcut does nothing on these displays.", bundle: .module))
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 10) {
                choice(
                    symbol: "macwindow.on.rectangle",
                    caption: model.canCapture
                        ? String(localized: "The windows as they are now.", bundle: .module)
                        : String(localized: "Connect these displays to capture.", bundle: .module)
                ) {
                    BusyButton(busy: model.isCapturing) {
                        Task { await model.startCapture() }
                    } label: {
                        Text("Capture Current Windows…", bundle: .module)
                    }
                    .disabled(!model.canCapture)
                }
                choice(symbol: "doc.on.doc",
                       caption: String(localized: "Another variant or layout.", bundle: .module)) {
                    let sources = model.copySources
                    Menu {
                        CopyMenuItems(model: model, sources: sources)
                    } label: {
                        Text("Copy From", bundle: .module)
                    }
                    .fixedSize()
                    .disabled(sources.isEmpty)
                }
                choice(symbol: "plus.rectangle",
                       caption: String(localized: "Add apps one at a time.", bundle: .module)) {
                    Button { model.startEmpty() } label: { Text("Start Empty", bundle: .module) }
                }
            }
            .padding(.top, 12)
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .padding(.vertical, 10)
    }

    private func choice(symbol: String, caption: String, @ViewBuilder control: () -> some View) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Color.accentColor)
            control()
            Text(verbatim: caption).font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 116, alignment: .top)
        .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 8))
    }
}

/// The app's icon, from its bundle id.
struct LayoutAppIcon: View {
    let bundleID: String

    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
        } else {
            Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary)
        }
    }
}

enum LayoutText {
    static func zone(_ zone: Zone) -> String {
        switch zone {
        case .full: String(localized: "full screen", bundle: .module)
        case .left: String(localized: "left ½", bundle: .module)
        case .right: String(localized: "right ½", bundle: .module)
        case .keep: String(localized: "size kept", bundle: .module)
        case let .frame(_, _, width, height):
            ZonePreset.matching(zone).map(preset)
                ?? "\(Int((width * 100).rounded())) × \(Int((height * 100).rounded())) %"
        }
    }

    static func preset(_ preset: ZonePreset) -> String {
        switch preset {
        case .full: String(localized: "full screen", bundle: .module)
        case .leftHalf: String(localized: "left ½", bundle: .module)
        case .rightHalf: String(localized: "right ½", bundle: .module)
        case .leftThird: String(localized: "left ⅓", bundle: .module)
        case .centerThird: String(localized: "centre ⅓", bundle: .module)
        case .rightThird: String(localized: "right ⅓", bundle: .module)
        case .leftTwoThirds: String(localized: "left ⅔", bundle: .module)
        case .rightTwoThirds: String(localized: "right ⅔", bundle: .module)
        case .topLeft: String(localized: "top left ¼", bundle: .module)
        case .topRight: String(localized: "top right ¼", bundle: .module)
        case .bottomLeft: String(localized: "bottom left ¼", bundle: .module)
        case .bottomRight: String(localized: "bottom right ¼", bundle: .module)
        case .center: String(localized: "centre", bundle: .module)
        case .topHalf: String(localized: "top ½", bundle: .module)
        case .bottomHalf: String(localized: "bottom ½", bundle: .module)
        }
    }

    /// "PA278CGV · L1 · left ½".
    static func `where`(_ placement: Placement, in variant: LayoutVariant) -> String {
        let display = variant.displays.indices.contains(placement.display)
            ? CurrentDisplays.title([variant.displays[placement.display]]) : "?"
        return ([display] + (placement.workspace.map { [$0] } ?? []) + [zone(placement.zone)])
            .joined(separator: " · ")
    }
}
