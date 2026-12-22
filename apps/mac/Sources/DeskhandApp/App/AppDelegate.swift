import AppKit
import os
import DeskhandCore

public final class AppDelegate: NSObject, NSApplicationDelegate {
    public static let shared = AppDelegate()

    static let bundleIdentifier = "com.teziovsky.deskhand"
    private static let log = Logger(subsystem: bundleIdentifier, category: "AppDelegate")

    /// Built in `applicationDidFinishLaunching` once this is known to be the only instance,
    /// so a second instance never reads the settings file or touches the devices.
    private var services: AppServices?
    private var statusItemController: StatusItemController?
    private var attentionObservation: Task<Void, Never>?
    private let terminationSignals = TerminationSignals()

    override private init() {
        super.init()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        if let other = Self.otherRunningInstance() {
            Self.log.info("Another instance is running (pid \(other.processIdentifier)); activating it and quitting")
            other.activate()
            NSApp.terminate(nil)
            return
        }
        // `kill` and the like quit through `applicationWillTerminate` (macOS's ⌘⇥ and the devices are restored).
        terminationSignals.install { NSApp.terminate(nil) }
        AXWindows.limitMessagingTimeout()
        let services = AppServices()
        self.services = services
        // Text fields (the switcher's search, the settings) need an Edit menu for ⌘A/⌘C/⌘V/⌘X/⌘Z.
        NSApp.mainMenu = MainMenu.make(updates: services.updates.model.isSupported)
        let statusItem = StatusItemController(
            openSettings: { services.mainWindow.show(section: .general) },
            grantAccess: { services.onboarding.grantAccess() },
            showShelf: { services.shelfPresenter.show(reason: .user) },
            dropOnIcon: { services.shelf.add(from: $0) })
        statusItem.displayItems = { services.displaysInMenu ? services.displayMenu.items() : [] }
        statusItem.dropTarget?.isEnabled = { services.iconDropsEnabled }
        statusItem.showsShelf = { services.shelfInMenu }
        statusItem.shelfShortcut = { services.shelfShortcut }
        statusItem.layouts = { services.layouts.menuLayouts }
        statusItem.arrange = { services.layouts.arrange($0) }
        statusItem.availableUpdate = { services.updates.model.availableVersion }
        statusItem.showUpdate = { services.updates.model.checkNow() }
        statusItemController = statusItem
        services.onboardingIconFrame = { statusItem.iconScreenFrame }
        attentionObservation = Task { [onboarding = services.onboarding] in
            for await needsAttention in Observations({ onboarding.needsAttention }) {
                statusItem.update(needsAttention: needsAttention)
            }
        }
        services.start()
        // A new user: everything is off until they pick what they want.
        if services.isFirstRun { services.mainWindow.show(section: .general) }
    }

    /// `deskhand://switcher-refresh`: AeroSpace's `exec-on-workspace-change` says windows moved.
    /// `deskhand://workspaces?…`: the workspace names of sets with that many displays.
    public func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "deskhand" {
            if url.host == "switcher-refresh" {
                services?.switcher.refreshWindows()
                services?.layouts.workspaceChanged()
                if let page = services?.layoutSettings {
                    Task { await page.workspacesChanged() }
                }
            } else if let scheme = WorkspaceScheme(url: url) {
                // `deskhand://workspaces?count=…`: an AeroSpace script names the workspaces.
                services?.layoutSettings.apply(scheme)
                Self.log.info("Workspace names set for sets of \(scheme.displayCount) displays")
            }
        }
    }

    @objc func checkForUpdates(_ sender: Any?) {
        services?.updates.model.checkNow()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        services?.shutDown()
    }

    private static func otherRunningInstance() -> NSRunningApplication? {
        guard Bundle.main.bundleIdentifier == bundleIdentifier else { return nil }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .first { $0.processIdentifier != ownPID && !$0.isTerminated }
    }
}

/// The app's object graph: settings, devices, the scroll tap and the windows.
private final class AppServices {
    let mainWindow: MainWindowController
    let onboarding: AccessibilityOnboarding
    let shelf: ShelfModel
    let shelfPanel: ShelfPanelController
    let shelfPresenter: ShelfPresenter
    /// The helper opens under the menu bar icon.
    var onboardingIconFrame: () -> CGRect? {
        get { onboardingWindows.iconFrame }
        set { onboardingWindows.iconFrame = newValue }
    }
    var shelfShortcut: KeyCombo? { settingsStore.settings.shelf.showHideShortcut }
    var displaysInMenu: Bool { settingsStore.settings.displays.enabled && settingsStore.settings.displays.showInMenu }
    var iconDropsEnabled: Bool { settingsStore.settings.shelf.enabled && settingsStore.settings.shelf.menuBarIconDrop }
    var shelfInMenu: Bool { settingsStore.settings.shelf.enabled }
    /// No settings file yet (and none waiting in a folder that is away).
    let isFirstRun: Bool
    let switchboard = ModuleSwitchboard()
    let modules: ModulesModel
    let updates = SparkleUpdates()
    private let dragWatcher = DragWatcher()
    // Displays
    let displayMenu: DisplayMenu
    private let displayManager: DisplayManager
    private let modeSwitcher: ModeSwitcher
    private let modeConfirm: ModeConfirmWindow
    private let blueLight = BlueLightFilter()
    private let brightnessKeys = BrightnessKeys()
    private let brightnessHUD = BrightnessHUD()
    private var displayObservers: [Any] = []
    private var blueLightTimer: Timer?
    private lazy var notchTarget = NotchDropTarget(onDrop: { [weak self] in self?.shelf.add(from: $0) ?? false })
    private let shelfService: ShelfServiceProvider
    private let serviceFocus = ServiceFocusReturn()
    private let settingsStore: SettingsStore
    private var shelfHotKey: HotKey?
    private var shelfHotKeyCombo: KeyCombo?
    private var shortcutGesture = ShortcutGesture()
    private var holdTask: Task<Void, Never>?
    private let shortcutLink: ShortcutLink
    private let onboardingWindows: OnboardingWindows
    private let permissions: Permissions
    private let tapStatus = ScrollTapStatus()
    private let pointerDevices: HIDPointerDevices
    private let scrollTap: ScrollEventTap
    private let gestureTap: GestureEventTap
    let gestureRunner = GestureActionRunner()
    let switcher: SwitcherModule
    let layouts: LayoutsModule
    let layoutSettings: LayoutsSettingsModel

    private static func makeShelfSettings(
        store: SettingsStore, shelf: ShelfModel, panel: ShelfPanelController, presenter: ShelfPresenter,
        shortcutLink: ShortcutLink
    ) -> ShelfSettingsModel {
        let model = ShelfSettingsModel(
            store: store, shelf: shelf,
            hooks: .init(
                applyShortcut: { shortcutLink.apply($0) },
                showShelf: { [weak presenter] in presenter?.show(reason: .user) },
                settingsChanged: { [weak presenter, weak panel] in
                    panel?.apply($0)
                    presenter?.settingsChanged($0)
                },
                preview: { [weak presenter] _ in presenter?.preview() }))
        panel.onDock = { [weak model] in model?.dock(at: $0) }
        panel.onUndock = { [weak model] in model?.undock() }
        return model
    }

    init() {
        // A previous run that crashed or was killed may have left macOS's ⌘⇥ / ⌘` off: give them back first.
        SymbolicHotKeys.live.restoreLedger()
        let permissions = Permissions()
        self.permissions = permissions
        let shelfStore = ShelfStore()
        let shelf = ShelfModel(store: shelfStore, importer: DropImporter(itemsDirectory: shelfStore.itemsDirectory))
        let shelfPanel = ShelfPanelController(model: shelf)
        self.shelf = shelf
        self.shelfPanel = shelfPanel
        let deviceRouter = DeviceRouter()
        // The settings may live in a folder the user picked (e.g. iCloud Drive, for reinstalls).
        let settingsLocation = SettingsLocation(defaults: .standard)
        let resolvedSettings = settingsLocation.resolve()
        // Shortcuts are also exported next to the default settings file, for scripts that list shortcuts.
        let settingsStore = SettingsStore(fileURL: resolvedSettings.url, exportURL: SettingsStore.defaultExportURL)
        let launchOutcome = settingsStore.load()
        isFirstRun = launchOutcome == .missingFile && resolvedSettings.unavailableFolder == nil
        // A slider being dragged or a name being typed saves on every step: at most one disk write a second.
        settingsStore.throttle = WriteThrottle(
            interval: 1, now: { ProcessInfo.processInfo.systemUptime },
            requestFlush: { [weak settingsStore] delay in
                Task {
                    try? await Task.sleep(for: .seconds(delay))
                    settingsStore?.flushDeferredWrite()
                }
            })
        self.settingsStore = settingsStore
        shelfService = ShelfServiceProvider(
            model: shelf, isEnabled: { settingsStore.settings.shelf.enabled },
            added: { [serviceFocus] in serviceFocus.serviceHandled() })
        modules = ModulesModel(store: settingsStore, switchboard: switchboard)
        switcher = SwitcherModule(settings: { settingsStore.settings.switcher })
        let layouts = LayoutsModule.live(settings: { settingsStore.settings.layouts })
        self.layouts = layouts
        let presenter = Self.makeShelfPresenter(shelf: shelf, panel: shelfPanel, store: settingsStore)
        shelfPresenter = presenter
        shelfPanel.apply(settingsStore.settings.shelf)
        Self.wire(shelf: shelf, panel: shelfPanel, presenter: presenter)
        let shortcutLink = ShortcutLink()
        self.shortcutLink = shortcutLink
        let box = MouseSettingsBox(settingsStore.settings.mouse)
        let applier = PointerApplier()
        let devices = HIDPointerDevices(router: deviceRouter, settings: { box.get() }, applier: applier)
        let tap = ScrollEventTap(router: deviceRouter, settings: { box.get() })
        pointerDevices = devices
        scrollTap = tap
        gestureTap = GestureEventTap(router: deviceRouter, settings: { box.get() }, fire: { [gestureRunner] in
            gestureRunner.run($1)
        })
        let mouse = MouseController(
            store: settingsStore, box: box, applier: applier,
            targets: { devices.connectedTargets() },
            isAvailable: PrivateHID.shared != nil)
        devices.onDevicesChange = { [weak mouse] in mouse?.setConnected($0) }
        mouse.testGesture = { [gestureRunner] in gestureRunner.run($0) }
        // The onboarding is built after the windows; the General page reaches it through this.
        let onboardingLink = OnboardingLink()
        let general = GeneralSettingsModel(
            store: settingsStore, mouseBox: box, permissions: permissions, tapStatus: tapStatus,
            launchOutcome: launchOutcome,
            location: settingsLocation, unavailableFolder: resolvedSettings.unavailableFolder,
            hooks: .init(
                reapplyDevices: { [switchboard, modules] in
                    modules.refresh()
                    switchboard.apply(settingsStore.settings)
                    devices.reapplyAll()
                    mouse.refresh()
                    shortcutLink.refreshPage()
                    _ = shortcutLink.apply(settingsStore.settings.shelf.showHideShortcut)
                },
                prepareForRelaunch: {
                    try? settingsStore.flush()
                    Self.shutDown(devices: devices, tap: tap)
                },
                grantAccessibility: { onboardingLink.onboarding?.grantAccess() }))
        settingsStore.onDeferredWriteError = { [weak general] in general?.deferredSaveFailed($0) }
        let shelfSettings = Self.makeShelfSettings(
            store: settingsStore, shelf: shelf, panel: shelfPanel, presenter: presenter, shortcutLink: shortcutLink)
        let switcherSettings = SwitcherSettingsModel.live(
            store: settingsStore, switcher: switcher, box: box, mouse: mouse)
        let layoutSettings = Self.makeLayoutSettings(store: settingsStore, layouts: layouts, switcher: switcher)
        self.layoutSettings = layoutSettings
        let displaysModel = Self.makeDisplays(store: settingsStore, blueLight: blueLight)
        shortcutLink.refreshPage = { [weak shelfSettings, weak presenter, switcher] in
            displaysModel.refresh()
            shelfSettings?.refresh()
            presenter?.settingsChanged(settingsStore.settings.shelf)
            switcherSettings.refresh()
            if switcher.isRunning { switcher.controller.applySettings(settingsStore.settings.switcher) }
            layoutSettings.refresh()
            layouts.applySettings(settingsStore.settings.layouts)
        }
        displayManager = displaysModel.manager
        modeSwitcher = displaysModel.switcher
        modeConfirm = ModeConfirmWindow(switcher: displaysModel.switcher)
        displayMenu = DisplayMenu(model: displaysModel)
        let mainWindow = MainWindowController(
            general: general, mouse: mouse, shelf: shelfSettings, displays: displaysModel,
            switcher: switcherSettings, layouts: layoutSettings, screenRecording: switcher.screenRecording,
            modules: modules, updates: updates.model)
        self.mainWindow = mainWindow
        let onboarding = AccessibilityOnboarding(
            permissions: permissions,
            isNeeded: settingsStore.settings.needsAccessibility,
            hooks: .init(openSettings: { mainWindow.show(section: .general) }))
        self.onboarding = onboarding
        modules.onChange = { [weak onboarding] in
            onboarding?.needChanged(settingsStore.settings.needsAccessibility)
        }
        onboardingLink.onboarding = onboarding
        onboardingWindows = OnboardingWindows(onboarding: onboarding, permissions: permissions)
    }

    private static func makeLayoutSettings(
        store: SettingsStore, layouts: LayoutsModule, switcher: SwitcherModule
    ) -> LayoutsSettingsModel {
        LayoutsSettingsModel(store: store, hooks: .init(
            apply: { [weak layouts] in layouts?.applySettings($0) ?? true },
            arrange: { [weak layouts] in await layouts?.arrangeNow($0) },
            currentDisplays: { CurrentDisplays.live() },
            capture: { await LayoutCapturer.live(current: $0) },
            aerospace: { await AeroSpaceLayoutState.live() },
            setRecording: { [weak switcher] recording in
                guard let switcher else { return }
                if recording {
                    switcher.controller.beginRecording()
                } else {
                    switcher.controller.endRecording(resume: switcher.isRunning)
                }
            },
            runningApps: {
                let own = Bundle.main.bundleIdentifier
                return NSWorkspace.shared.runningApplications.compactMap { app in
                    guard app.activationPolicy == .regular, let id = app.bundleIdentifier, id != own else { return nil }
                    return OfferedApp(bundleID: id, name: app.localizedName ?? id)
                }
            }))
    }

    private static func makeShelfPresenter(
        shelf: ShelfModel, panel shelfPanel: ShelfPanelController, store settingsStore: SettingsStore
    ) -> ShelfPresenter {
        ShelfPresenter(
            model: shelf, settings: settingsStore.settings.shelf,
            driver: .init(
                present: { [weak shelfPanel] in shelfPanel?.present($0) },
                dismiss: { [weak shelfPanel] in shelfPanel?.dismiss($0) }),
            // The shelf lives on the pointer's screen, so "near the edge" means that screen's edge.
            screen: { point in
                let main = NSScreen.screens.first?.frame ?? .zero
                guard settingsStore.settings.shelf.followPointerScreen else { return main }
                return NSScreen.screens.first { $0.frame.contains(point) }?.frame ?? main
            })
    }

    /// The shelf, its panel and its presenter tell each other what happens.
    private static func wire(shelf: ShelfModel, panel shelfPanel: ShelfPanelController, presenter: ShelfPresenter) {
        shelf.onAdded = { [weak presenter] in presenter?.itemsAdded() }
        shelf.onContentsChanged = { [weak presenter, weak shelfPanel] in
            presenter?.syncPointer(shelfPanel?.isPointerOver ?? false)
            presenter?.contentsChanged()
            shelfPanel?.contentsChanged()
        }
        shelfPanel.onCloseRequest = { [weak presenter] in presenter?.dismiss() }
        shelfPanel.onPointer = { [weak presenter] in $0 ? presenter?.pointerEntered() : presenter?.pointerLeft() }
        shelfPanel.onDropAccepted = { [weak presenter] in presenter?.dropAccepted() }
    }

    func start() {
        startDisplayTracking()
        pointerDevices.start()
        serviceFocus.start()
        NSApp.servicesProvider = shelfService
        NSUpdateDynamicServices()
        shortcutLink.apply = { [weak self] in self?.applyShelfShortcut($0) ?? false }
        dragWatcher.onStart = { [weak self] info in
            guard let self else { return }
            shelfPresenter.dragStarted(info)
            // The notch follows Appear while dragging.
            notchTarget.setOffered(shelfPresenter.notchOffered(fn: info.fn))
            notchTarget.setReady(shelfPresenter.wantsShelf(at: info.pointer, fn: info.fn))
        }
        dragWatcher.onMove = { [weak self] pointer, fn in
            guard let self else { return }
            shelfPresenter.dragMoved(to: pointer, fn: fn)
            notchTarget.setOffered(shelfPresenter.notchOffered(fn: fn))
            notchTarget.setReady(shelfPresenter.wantsShelf(at: pointer, fn: fn))
        }
        dragWatcher.onEnd = { [weak self] in
            guard let self else { return }
            shelfPresenter.syncPointer(shelfPanel.isPointerOver)
            shelfPresenter.dragEnded()
            notchTarget.dragEnded()
        }
        shelfPresenter.contentsChanged()

        // Every permission check (re)tries the taps: creating one can lag a fresh Accessibility grant.
        permissions.onUpdate = { [weak self] in
            guard let self else { return }
            if switchboard.isRunning(.mouse) {
                startScrollTap()
                gestureTap.start()
            }
            if permissions.accessibility {
                if switchboard.isRunning(.displays) { brightnessKeys.start() }
            } else {
                // Like the scroll tap: taps that hold keys back must go with the permission.
                brightnessKeys.stop()
                switcher.accessibilityRevoked()
            }
            // Also without a module switch: the brightness keys have their own one.
            onboarding.needChanged(settingsStore.settings.needsAccessibility)
            onboarding.permissionChanged()
        }
        registerModules()
        switchboard.apply(settingsStore.settings)
        onboarding.appLaunched()
        updates.start()
    }

    /// Registers the show/hide shortcut. The old one is replaced only when the new one registers.
    @discardableResult
    func applyShelfShortcut(_ combo: KeyCombo?) -> Bool {
        // Switched off: nothing registers; the shortcut stays saved for when the shelf is back.
        let combo = settingsStore.settings.shelf.enabled ? combo : nil
        if combo == shelfHotKeyCombo, combo == nil || shelfHotKey != nil { return true }
        guard let combo else {
            shelfHotKey = nil
            shelfHotKeyCombo = nil
            return true
        }
        let hotKey = HotKey(
            combo: combo,
            pressed: { [weak self] in self?.shortcutPressed() },
            released: { [weak self] in self?.shortcutReleased() })
        guard let hotKey else { return false }
        shelfHotKey = hotKey
        shelfHotKeyCombo = combo
        return true
    }

    // MARK: Shortcut gestures

    private func shortcutPressed() {
        perform(shortcutGesture.pressed(at: ProcessInfo.processInfo.systemUptime))
        holdTask?.cancel()
        holdTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(ShortcutGesture.holdDuration + 0.02))
            guard let self, !Task.isCancelled else { return }
            perform(shortcutGesture.tick(at: ProcessInfo.processInfo.systemUptime))
        }
    }

    private func shortcutReleased() {
        holdTask?.cancel()
        perform(shortcutGesture.released(at: ProcessInfo.processInfo.systemUptime))
    }

    private func perform(_ action: ShortcutGesture.Action?) {
        switch action {
        case .toggle:
            shelfPresenter.toggle()
        case .restore:
            if shelf.restoreLastRemoved() { shelfPresenter.show(reason: .user) }
        case .saveClipboard:
            shelf.saveClipboard()
            shelfPresenter.show(reason: .user)
        case nil:
            break
        }
    }

    /// Devices first (the user-visible state), then the tap; both are idempotent.
    func shutDown() {
        permissions.onUpdate = {}
        try? settingsStore.flush()
        switchboard.stopAll()
        brightnessKeys.stop()
        blueLight.restoreAll()
        // Quitting during a mode countdown: the mode was not kept.
        if modeSwitcher.countdown != nil { modeSwitcher.revert() }
        dragWatcher.stop()
        Self.shutDown(devices: pointerDevices, tap: scrollTap)
    }

    private static func shutDown(devices: HIDPointerDevices, tap: ScrollEventTap) {
        devices.restoreAll()
        tap.stop()
    }

    private func startScrollTap() {
        let tap = scrollTap
        if !permissions.accessibility { tapStatus.permissionRevoked { tap.stop() } }
        tapStatus.attemptStart(accessibilityGranted: permissions.accessibility) { tap.start() }
    }
}

extension AppServices {
    // MARK: Displays

    private static func makeDisplays(store: SettingsStore, blueLight: BlueLightFilter) -> DisplaysPageModel {
        let manager = DisplayManager(source: .live, store: store)
        let model = DisplaysPageModel(
            store: store, manager: manager, switcher: ModeSwitcher(store: store), presets: PresetController(),
            hooks: .init(settingsChanged: { [weak manager] settings in
                guard settings.enabled else { return }
                blueLight.apply(settings.blueLight, to: manager?.displays.map { ($0.id, $0.key.id) } ?? [])
            }))
        model.blueLight = blueLight
        return model
    }

    /// The display list (the Displays page needs it even while the module is off) and the mode safety check.
    private func startDisplayTracking() {
        Task { [weak self] in
            guard let self else { return }
            await displayManager.refresh()
            modeSwitcher.launchCheck(displayManager.displays)
            applyBlueLight()
        }
        displayObservers.append(DisplayReconfigurationObserver { [weak self] in self?.displaysChanged() })
        displayObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.displaysChanged(woke: true) } })
        brightnessKeys.onStep = { [weak self] up, fine in self?.brightnessKeyPressed(up: up, fine: fine) ?? false }
    }

    private func startDisplays() {
        // macOS puts the displays' own gamma back after profile changes; keep the filter on.
        blueLightTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.blueLight.reapply() }
        }
        brightnessKeys.start()
        applyBlueLight()
    }

    private func stopDisplays() {
        brightnessKeys.stop()
        blueLightTimer?.invalidate()
        blueLightTimer = nil
        blueLight.restoreAll()
    }

    private func displaysChanged(woke: Bool = false) {
        Task { [weak self] in
            guard let self else { return }
            await displayManager.refresh(rebuildBackends: woke)
            modeSwitcher.displaysChanged(displayManager.displays)
            applyBlueLight()
        }
    }

    private func applyBlueLight() {
        guard settingsStore.settings.displays.enabled else { return }
        blueLight.apply(
            settingsStore.settings.displays.blueLight,
            to: displayManager.displays.map { ($0.id, $0.key.id) })
    }

    /// False when no display could change (the key then goes to macOS).
    private func brightnessKeyPressed(up: Bool, fine: Bool) -> Bool {
        // Switched off: the keys go to macOS as before.
        guard settingsStore.settings.displays.brightnessKeys else { return false }
        let changed = displayManager.stepBrightness(up: up, fine: fine, at: NSEvent.mouseLocation)
        guard let first = changed.first else { return false }
        guard settingsStore.settings.displays.showOverlay else { return true }
        let title = changed.count > 1 ? String(localized: "All displays", bundle: .module) : first.name
        brightnessHUD.show(title: title, value: first.brightness, count: changed.count, on: changed.map(\.frame))
        return true
    }

    // MARK: Modules

    private func registerModules() {
        switchboard.register(.mouse, .init(
            start: { [weak self] in self?.startMouse() }, stop: { [weak self] in self?.stopMouse() }))
        switchboard.register(.displays, .init(
            start: { [weak self] in self?.startDisplays() }, stop: { [weak self] in self?.stopDisplays() }))
        switchboard.register(.shelf, .init(
            start: { [weak self] in self?.startShelf() }, stop: { [weak self] in self?.stopShelf() }))
        switchboard.register(.switcher, .init(start: switcher.start, stop: switcher.stop))
        switchboard.register(.layouts, .init(start: layouts.start, stop: layouts.stop))
        gestureRunner.showSwitcher = { [weak switcher] in switcher?.controller.openSticky(shortcutID: $0) }
    }

    private func startMouse() {
        pointerDevices.isApplying = true
        pointerDevices.reapplyAll()
        startScrollTap()
        gestureTap.start()
    }

    private func stopMouse() {
        pointerDevices.isApplying = false
        pointerDevices.restoreAll()
        tapStatus.switchedOff { scrollTap.stop() }
        gestureTap.stop()
    }

    private func startShelf() {
        applyShelfShortcut(settingsStore.settings.shelf.showHideShortcut)
        dragWatcher.start()
    }

    private func stopShelf() {
        shelfPresenter.dismiss()
        applyShelfShortcut(nil)
        dragWatcher.stop()
        notchTarget.dragEnded()
    }
}

/// Lets the settings reload hook, built before `self` exists, re-register the shelf shortcut.
private final class ShortcutLink {
    var apply: (KeyCombo?) -> Bool = { _ in false }
    var refreshPage: () -> Void = {}
}

/// Lets objects built before the onboarding reach it once it exists.
private final class OnboardingLink {
    weak var onboarding: AccessibilityOnboarding?
}
