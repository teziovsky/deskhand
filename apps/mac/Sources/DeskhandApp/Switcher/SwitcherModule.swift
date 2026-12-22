import AppKit
import os
import SwiftUI
import DeskhandCore

/// The Window Switcher module: windows, recently-used order, the ⌘⇥ controller, its keyboard tap and panel.
final class SwitcherModule {
    let controller: SwitcherController
    let cache = ThumbnailCache()
    let screenRecording = ScreenRecordingPermission()
    private let catalog = WindowCatalog()
    private let tracker = WindowFocusTracker()
    private let frontmost = FrontmostApp()
    private let icons = AppIcons()
    private let settings: () -> SwitcherSettings
    private var panel: NSPanel?
    private var outsideClick: Any?
    private var keyTap: SwitcherKeyTap?
    private(set) var isRunning = false

    init(settings: @escaping () -> SwitcherSettings) {
        self.settings = settings
        let catalog = catalog
        let tracker = tracker
        let frontmost = frontmost
        let focuser = WindowFocuser(settings: settings, usesAeroSpace: { AeroSpaceSource.isRunning })
        var present: () -> Void = {}
        var dismiss: () -> Void = {}
        var setKeyTap: (Bool) -> Bool = { _ in false }
        var searchStarted: () -> Void = {}
        controller = SwitcherController(deps: .init(
            cachedWindows: { catalog.cached },
            refreshWindows: { await catalog.refresh() },
            context: {
                let front = NSWorkspace.shared.frontmostApplication
                let onScreen = OnScreenWindows.current()
                return SwitcherContext(
                    activeBundleID: front?.bundleIdentifier, pointerScreenID: OnScreenWindows.pointerScreenID(),
                    activeWindowScreenID: tracker.mru.first.flatMap { onScreen[$0] }
                        .flatMap { OnScreenWindows.screenID(for: $0.bounds) },
                    mru: tracker.mru, appActivationOrder: tracker.appActivationOrder)
            },
            focus: { row in
                tracker.touch(row.id)
                focuser.focus(row)
            },
            act: { focuser.act($0, $1) },
            modifiersHeld: { SwitcherKeyTap.carbonModifiers(CGEventSource.flagsState(.combinedSessionState)) },
            present: { present() },
            dismiss: { dismiss() },
            setKeyTap: { setKeyTap($0) },
            registerHotKey: { combo, pressed in HotKey(combo: combo, pressed: pressed) },
            symbolic: .live,
            searchStarted: { searchStarted() },
            frontmostBundleID: { [frontmost] in frontmost.bundleID }))
        let keyTap = SwitcherKeyTap(controller: { [weak controller] in controller })
        self.keyTap = keyTap
        present = { [weak self] in self?.showPanel() }
        dismiss = { [weak self] in self?.hidePanel() }
        setKeyTap = { keyTap.setRunning($0) }
        searchStarted = { [weak self] in self?.giveSearchTheKeyboard() }
        tracker.onChange = { [weak self] in self?.focusChanged() }
        frontmost.onChange = { [weak controller] in controller?.frontmostAppChanged() }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        tracker.start()
        frontmost.start()
        catalog.refreshSoon()
        controller.applySettings(settings())
        warmUp()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        controller.stop()
        tracker.stop()
        frontmost.stop()
        cache.clear()
        catalog.clear()
        keyTap?.invalidate()
    }

    /// Accessibility was turned off while the app runs: an open list closes and the keyboard tap goes, so a
    /// tap this app may no longer run never stands between the keyboard and the other apps. The next ⌘⇥ makes
    /// a new one (once the permission is back).
    func accessibilityRevoked() {
        controller.cancel()
        keyTap?.invalidate()
    }

    /// AeroSpace's `exec-on-workspace-change` (via `deskhand://switcher-refresh`) and window events.
    func refreshWindows() {
        guard isRunning else { return }
        catalog.refreshSoon()
    }

    private func focusChanged() {
        refreshWindows()
        // The window that just got focus will look like this when the user leaves it. Only when a shortcut
        // shows thumbnails at all: a capture on every focus change is not free.
        if Self.usesThumbnails(settings()), screenRecording.granted, let id = tracker.mru.first {
            cache.captureLater(id, size: Self.thumbnailSize)
        }
    }

    static func usesThumbnails(_ settings: SwitcherSettings) -> Bool {
        settings.shortcuts.contains { $0.view == .thumbnails }
    }

    // MARK: Panel

    private static let thumbnailSize = CGSize(width: SwitcherMetrics.cardWidth, height: SwitcherMetrics.thumbnailHeight)

    private func showPanel() {
        guard let shortcut = controller.shortcut else { return }
        screenRecording.check()
        let screens = NSScreen.screens.compactMap { screen in
            OnScreenWindows.displayID(screen).map { (id: $0, frame: screen.visibleFrame) }
        }
        let pointer = NSEvent.mouseLocation
        let screenWidth = (screens.first { $0.frame.contains(pointer) } ?? screens.first)?.frame.width ?? 1440
        controller.columns = shortcut.view == .thumbnails ? SwitcherMetrics.columns(screenWidth: screenWidth) : 1
        let size = SwitcherMetrics.size(view: shortcut.view, rows: controller.rows.count, columns: controller.columns)
        let frame = SwitcherPanelPlacement.frame(
            size: size, showOn: settings().showOn, screens: screens, pointer: pointer,
            activeWindowScreen: tracker.mru.first.flatMap { OnScreenWindows.current()[$0] }
                .flatMap { OnScreenWindows.screenID(for: $0.bounds) })
        let thumbnails = shortcut.view == .thumbnails && screenRecording.granted
        let panel = preparedPanel()
        // A fresh SwiftUI host every time (~9 ms): a host kept across hides could stop following the
        // controller, showing an old selection while ⇥ moved the real one.
        panel.contentView = NSHostingView(rootView: SwitcherPanelView(
            controller: controller, cache: cache, icons: icons, thumbnailsAllowed: thumbnails)
            .frame(width: frame.width, height: frame.height))
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        if thumbnails {
            let ids = controller.rows.filter { !$0.isWindowlessApp }.map(\.id)
            let cache = cache
            Task {
                await cache.refresh(ids: ids, size: Self.thumbnailSize)
            }
        }
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            MainActor.assumeIsolated { self?.controller.cancel() }
        }
    }

    private func hidePanel() {
        panel?.orderOut(nil)
        panel?.contentView = nil
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        outsideClick = nil
    }

    /// The panel and its SwiftUI host are made once (the first build takes ~65 ms) and reused.
    private func preparedPanel() -> NSPanel {
        if let panel { return panel }
        let panel = makePanel()
        self.panel = panel
        return panel
    }

    /// At module start: build the panel, lay out a list once and create the key tap, so the first ⌘⇥ is quick.
    private func warmUp() {
        let panel = preparedPanel()
        // SwiftUI's first host costs ~65 ms; building one here makes the first ⌘⇥ as quick as the rest.
        let hosting = NSHostingView(rootView: SwitcherPanelView(
            controller: controller, cache: cache, icons: icons, thumbnailsAllowed: false)
            .frame(width: SwitcherMetrics.listWidth, height: 300))
        panel.contentView = hosting
        panel.setFrame(CGRect(x: -10_000, y: -10_000, width: SwitcherMetrics.listWidth, height: 300), display: false)
        hosting.layoutSubtreeIfNeeded()
        panel.contentView = nil
        keyTap?.prepare()
    }

    /// Search started: the panel becomes the key window without activating this app (as Spotlight does), so
    /// its text field gets the typing. If it cannot, the key tap keeps typing into the query.
    private func giveSearchTheKeyboard() {
        guard let panel, panel.isVisible else { return }
        panel.makeKey()
        controller.searchFieldActive = panel.isKeyWindow
    }

    private func makePanel() -> NSPanel {
        let panel = SwitcherPanelWindow(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        return panel
    }
}

/// The switcher's panel; it can take the keyboard (for the search field) without activating the app.
private final class SwitcherPanelWindow: NSPanel {
    override var canBecomeKey: Bool { true }
}
