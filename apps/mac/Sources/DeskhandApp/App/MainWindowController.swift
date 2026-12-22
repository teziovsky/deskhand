import AppKit
import SwiftUI
import DeskhandCore

enum MainWindowSection: Hashable, CaseIterable {
    case general
    case mouse
    case displays
    case shelf
    case switcher
    case layouts

    var title: String {
        switch self {
        case .general: String(localized: "General", bundle: .module)
        case .mouse: String(localized: "Mouse", bundle: .module)
        case .displays: String(localized: "Displays", bundle: .module)
        case .shelf: String(localized: "Shelf", bundle: .module)
        case .switcher: String(localized: "Window Switcher", bundle: .module)
        case .layouts: String(localized: "Layouts", bundle: .module)
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .mouse: "computermouse"
        case .displays: "display"
        case .shelf: "tray"
        case .switcher: "rectangle.on.rectangle"
        case .layouts: "rectangle.3.group"
        }
    }

    var tileColor: Color {
        switch self {
        case .general: Color(red: 0x8E / 255, green: 0x8E / 255, blue: 0x93 / 255)
        case .mouse: Color(red: 0x0A / 255, green: 0x84 / 255, blue: 0xFF / 255)
        case .displays: Color(red: 0x5E / 255, green: 0x5C / 255, blue: 0xE6 / 255)
        case .shelf: Color(red: 0x30 / 255, green: 0xB0 / 255, blue: 0xC7 / 255)
        case .switcher: Color(red: 0xFF / 255, green: 0x9F / 255, blue: 0x0A / 255)
        case .layouts: Color(red: 0x34 / 255, green: 0xC7 / 255, blue: 0x59 / 255)
        }
    }

    /// The module this page switches; nil for General.
    var module: AppModule? {
        switch self {
        case .general: nil
        case .mouse: .mouse
        case .displays: .displays
        case .shelf: .shelf
        case .switcher: .switcher
        case .layouts: .layouts
        }
    }

    func isOff(in modules: ModulesModel) -> Bool {
        module.map { !modules.isEnabled($0) } ?? false
    }

    /// A module that is not built yet would be listed as "soon".
    var isAvailable: Bool {
        switch self {
        case .general, .mouse, .displays, .shelf, .switcher, .layouts: true
        }
    }
}

@Observable
final class MainWindowModel {
    private(set) var selection: MainWindowSection? = .general

    func select(_ section: MainWindowSection) {
        if section.isAvailable { selection = section }
    }
}

private struct MainWindowView: View {
    let model: MainWindowModel
    let general: GeneralSettingsModel
    let mouse: MouseController
    let shelf: ShelfSettingsModel
    let displays: DisplaysPageModel
    let switcher: SwitcherSettingsModel
    let layouts: LayoutsSettingsModel
    let screenRecording: ScreenRecordingPermission
    let modules: ModulesModel
    let updates: UpdatesModel

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { model.selection }, set: { $0.map(model.select) })) {
                ForEach(MainWindowSection.allCases, id: \.self) { section in
                    SidebarRow(section: section, isOff: section.isOff(in: modules))
                        .tag(section)
                        .selectionDisabled(!section.isAvailable)
                }
            }
            // Ignored in this hand-made window; `SidebarWidth` sets the same values on the split view.
            .navigationSplitViewColumnWidth(min: 220, ideal: 245, max: 300)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            switch model.selection {
            case .shelf:
                ShelfSettingsView(model: shelf)
                    .navigationTitle(MainWindowSection.shelf.title)
                    .settingsChrome(canGoBack: false, canGoForward: false, back: {}, forward: {})
            case .displays:
                DisplaysSettingsView(model: displays)
            case .switcher:
                SwitcherSettingsView(model: switcher, screenRecording: screenRecording)
            case .layouts:
                LayoutsSettingsView(model: layouts)
            case .general, nil:
                GeneralSettingsView(model: general, updates: updates)
                    .navigationTitle(MainWindowSection.general.title)
                    .settingsChrome(canGoBack: false, canGoForward: false, back: {}, forward: {})
            case .mouse:
                MouseSettingsView(controller: mouse, tapStatus: general.tapStatus)
            }
        }
        .environment(modules)
    }
}

extension View {
    /// The toolbar every settings page shares, as in System Settings: back/forward always there (so the
    /// toolbar never changes height) and no title (the page header shows it). Pushed pages need it too,
    /// because their toolbar replaces the one around the stack.
    func settingsChrome(
        canGoBack: Bool, canGoForward: Bool, back: @escaping () -> Void, forward: @escaping () -> Void
    ) -> some View {
        toolbar {
            ToolbarItem(placement: .navigation) {
                BackForwardButtons(canGoBack: canGoBack, canGoForward: canGoForward, back: back, forward: forward)
            }
        }
        .toolbar(removing: .title)
    }
}

private struct BackForwardButtons: View {
    let canGoBack: Bool
    let canGoForward: Bool
    let back: () -> Void
    let forward: () -> Void

    var body: some View {
        ControlGroup {
            Button(action: back) {
                Label { Text("Back", bundle: .module) } icon: { Image(systemName: "chevron.left") }
            }
            .disabled(!canGoBack)
            Button(action: forward) {
                Label { Text("Forward", bundle: .module) } icon: { Image(systemName: "chevron.right") }
            }
            .disabled(!canGoForward)
        }
        .controlGroupStyle(.navigation)
    }
}

private struct SidebarRow: View {
    let section: MainWindowSection
    var isOff = false

    var body: some View {
        Label {
            HStack {
                Text(section.title)
                if !section.isAvailable {
                    Spacer()
                    Text("soon", bundle: .module).font(.caption).foregroundStyle(.tertiary)
                } else if isOff {
                    Spacer()
                    Text("Off", bundle: .module).font(.caption).foregroundStyle(.secondary)
                }
            }
        } icon: {
            SectionTile(symbol: section.symbol, color: section.tileColor).opacity(isOff ? 0.45 : 1)
        }
        .foregroundStyle(section.isAvailable ? .primary : .secondary)
    }
}

final class MainWindowController: NSObject, NSWindowDelegate {
    private let model = MainWindowModel()
    private let presence = ForegroundPresence()
    private let general: GeneralSettingsModel
    private let mouse: MouseController
    private let shelf: ShelfSettingsModel
    private let displays: DisplaysPageModel
    private let switcher: SwitcherSettingsModel
    private let layouts: LayoutsSettingsModel
    private let screenRecording: ScreenRecordingPermission
    private let modules: ModulesModel
    private let updates: UpdatesModel
    private var window: NSWindow?

    init(general: GeneralSettingsModel, mouse: MouseController, shelf: ShelfSettingsModel,
         displays: DisplaysPageModel, switcher: SwitcherSettingsModel, layouts: LayoutsSettingsModel,
         screenRecording: ScreenRecordingPermission, modules: ModulesModel, updates: UpdatesModel) {
        self.modules = modules
        self.updates = updates
        self.layouts = layouts
        self.switcher = switcher
        self.screenRecording = screenRecording
        self.shelf = shelf
        self.displays = displays
        self.general = general
        self.mouse = mouse
        super.init()
    }

    func show(section: MainWindowSection) {
        model.select(section)
        if window == nil {
            // Bridging lets SwiftUI's toolbar and navigation title drive the real window chrome
            // (unified toolbar, floating glass sidebar), as in a SwiftUI Window scene.
            let root = MainWindowView(
                model: model, general: general, mouse: mouse, shelf: shelf, displays: displays, switcher: switcher,
                layouts: layouts, screenRecording: screenRecording, modules: modules, updates: updates)
            let hosting = NSHostingController(rootView: root)
            hosting.sceneBridgingOptions = [.toolbars, .title]
            hosting.sizingOptions = []
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 900, height: 640),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            window.contentViewController = hosting
            // The hosting controller does not size the window (sizingOptions is empty), so set it after.
            window.setContentSize(NSSize(width: 900, height: 640))
            window.toolbarStyle = .unified
            window.contentMinSize = NSSize(width: 780, height: 520)
            window.isReleasedWhenClosed = false
            // Opens on the Space the user is on, not where it was last.
            window.collectionBehavior.insert(.moveToActiveSpace)
            window.delegate = self
            window.center()
            self.window = window
        }
        let isNew = window?.isVisible == false && !sidebarWidthSet
        presence.windowOpened()
        window?.makeKeyAndOrderFront(nil)
        if isNew, let window { widenSidebar(in: window) }
    }

    private var sidebarWidthSet = false

    /// Once, after the window's first layout (SwiftUI builds the split view a moment later): 245 pt, so
    /// "Window Switcher" fits; the user can still drag it between 220 and 300.
    private func widenSidebar(in window: NSWindow) {
        Task { [weak self] in
            for _ in 0..<20 {
                guard let frameView = window.contentView?.superview else { return }
                frameView.layoutSubtreeIfNeeded()
                if SidebarWidth.apply(in: frameView, min: 220, ideal: 245, max: 300) {
                    self?.sidebarWidthSet = true
                    return
                }
                try? await Task.sleep(for: .milliseconds(25))
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        presence.windowClosed()
    }
}
