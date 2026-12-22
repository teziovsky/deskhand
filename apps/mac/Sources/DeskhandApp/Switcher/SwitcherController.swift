import AppKit
import Observation
import os
import DeskhandCore

/// A key the open switcher handles (from `SwitcherKeyTap`).
nonisolated enum SwitcherKey: Equatable, Sendable {
    case tab(shift: Bool), up, down, left, right, enter, escape, backspace, slash
    /// A plain character (no ⌘): search text.
    case character(String)
    /// ⌘ plus a character: W/M/H/Q/F act on the selected window.
    case command(Character)
}

nonisolated enum WindowAction: Equatable, Sendable {
    case close, minimize, hide, quit, fullScreen

    init?(_ key: Character) {
        switch key {
        case "w": self = .close
        case "m": self = .minimize
        case "h": self = .hide
        case "q": self = .quit
        case "f": self = .fullScreen
        default: return nil
        }
    }
}

/// The switcher's state: which shortcut is open, the rows, the selection, the search, and when to switch.
///
/// Held mode (⌘⇥ held down): releasing the shortcut's modifiers (other than ⇧) switches. A quick tap switches
/// to the previous window without showing the list. Sticky mode (a gesture, a shortcut without modifiers, or
/// `/` to search): the list stays until Enter, a click or Esc.
@Observable
final class SwitcherController {
    struct Deps {
        /// The window list kept in memory (nil until the first refresh). ⌘⇥ uses it, so it never waits.
        var cachedWindows: () -> [SwitcherWindow]?
        /// Reads the windows again (AeroSpace, Accessibility); slow, so it runs after the list is shown.
        var refreshWindows: () async -> [SwitcherWindow]
        var context: () -> SwitcherContext
        var focus: (SwitcherWindow) -> Void
        var act: (WindowAction, SwitcherWindow) -> Void
        /// Carbon modifier bits held right now.
        var modifiersHeld: () -> UInt32
        var present: () -> Void
        var dismiss: () -> Void
        /// Starts or stops the keyboard tap that feeds `key` and `modifiersChanged`; false when it cannot start.
        var setKeyTap: (Bool) -> Bool
        /// Registers a global shortcut; nil when it cannot be registered. Keep the token to keep it.
        var registerHotKey: (KeyCombo, @escaping () -> Void) -> AnyObject?
        var symbolic: SymbolicHotKeys
        /// A search started: the panel takes the keyboard so its text field can edit the query.
        var searchStarted: () -> Void = {}
        /// Where the mouse pointer is (screen coordinates).
        var pointerLocation: () -> CGPoint = { NSEvent.mouseLocation }
        /// The bundle id of the app in front (exception apps keep their own shortcut).
        var frontmostBundleID: () -> String? = { nil }
    }

    private enum Mode: Equatable {
        case held(modifiers: UInt32)
        case sticky
    }

    private static let log = Logger(subsystem: "com.teziovsky.deskhand", category: "Switcher")
    private static let modifierMask = KeyCombo.command | KeyCombo.option | KeyCombo.control

    @ObservationIgnored private let deps: Deps
    private(set) var settings = SwitcherSettings()
    private(set) var isOpen = false
    private(set) var shortcut: SwitcherShortcut?
    /// The rows after the search.
    private(set) var rows: [SwitcherWindow] = []
    private(set) var selection = SwitcherSelection(count: 0, start: 0)
    private(set) var query = ""
    private(set) var isSearching = false
    /// The panel has the keyboard and its text field edits the query (else the key tap types into it).
    var searchFieldActive = false
    /// Columns of the thumbnail grid (↑↓ move by a row); 1 for the list.
    var columns = 1
    /// Shortcuts that could not be registered (taken by macOS or another app).
    private(set) var failedShortcuts: Set<UUID> = []
    @ObservationIgnored private(set) var loadTask: Task<Void, Never>?

    @ObservationIgnored private var mode = Mode.sticky
    @ObservationIgnored private var allRows: [SwitcherWindow] = []
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var releasedWhileLoading = false
    @ObservationIgnored private var pendingMoves = 0
    @ObservationIgnored private var hotKeys: [AnyObject] = []
    /// The combination each shortcut was last registered with (an exception app in front swaps some).
    @ObservationIgnored private var registered: [UUID: KeyCombo] = [:]
    @ObservationIgnored private var isRecording = false
    /// Bumped on every open, so a refresh from an earlier session never touches this one.
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var pointerAtOpen: CGPoint?
    /// False once the module stopped: swipes and stale hot keys open nothing.
    @ObservationIgnored private var isActive = false

    init(deps: Deps) {
        self.deps = deps
    }

    var selectedRow: SwitcherWindow? {
        rows.indices.contains(selection.index) ? rows[selection.index] : nil
    }

    var isSticky: Bool { mode == .sticky }

    // MARK: Settings and shortcuts

    /// Registers every shortcut (and ⇧ with it for backwards), borrowing macOS's own ⌘⇥ / ⌘` first.
    @discardableResult
    func applySettings(_ newSettings: SwitcherSettings) -> Bool {
        settings = newSettings
        isActive = true
        unregister()
        var failed: Set<UUID> = []
        let frontmost = deps.frontmostBundleID()
        for shortcut in newSettings.shortcuts {
            // The shortcut's own combination stays off for macOS too in an exception app: the app gets it.
            if let own = shortcut.combo, shortcut.effectiveCombo(frontmost: frontmost) != own {
                deps.symbolic.disable(SymbolicHotKeys.ids(for: own))
            }
            guard let combo = shortcut.effectiveCombo(frontmost: frontmost) else { continue }
            let reverse = combo.modifiers & KeyCombo.shift == 0
                ? KeyCombo(keyCode: combo.keyCode, modifiers: combo.modifiers | KeyCombo.shift) : nil
            let systemIDs = SymbolicHotKeys.ids(for: combo).union(reverse.map(SymbolicHotKeys.ids) ?? [])
            deps.symbolic.disable(systemIDs)
            let id = shortcut.id
            registered[id] = combo
            let pressed: () -> Void = { [weak self] in self?.shortcutPressed(id: id, combo: combo, reverse: false) }
            guard let token = deps.registerHotKey(combo, pressed) else {
                failed.insert(id)
                // Nothing would handle the key: macOS keeps its own shortcut.
                deps.symbolic.restore(systemIDs)
                Self.log.error("Switcher shortcut \(combo.displayString, privacy: .public) could not be registered")
                continue
            }
            hotKeys.append(token)
            if let reverse, let token = deps.registerHotKey(reverse, { [weak self] in
                self?.shortcutPressed(id: id, combo: combo, reverse: true)
            }) {
                hotKeys.append(token)
            }
        }
        failedShortcuts = failed
        return failed.isEmpty
    }

    /// Module off: closes, lets go of every shortcut and gives macOS its own back.
    func stop() {
        isActive = false
        if isOpen { close() }
        unregister()
    }

    /// Recording a shortcut: the switcher lets go of its hot keys and macOS's own ⌘⇥ / ⌘` stay off, so the
    /// recorder (a local key monitor) gets the key instead of the system switcher.
    func beginRecording() {
        isRecording = true
        hotKeys = []
        registered = [:]
        deps.symbolic.disable(Self.systemSwitcherIDs)
    }

    /// - Parameter resume: the module runs: register the shortcuts again; otherwise macOS gets its keys back.
    func endRecording(resume: Bool) {
        isRecording = false
        deps.symbolic.restoreAll()
        if resume { applySettings(settings) }
    }

    private static let systemSwitcherIDs: Set<Int32> = [1, 2, 27]

    /// Another app came to the front: swap the shortcuts whose exception apps it is in or leaves.
    /// Not while the list is open: its own shortcut must keep moving the selection; closing checks again.
    func frontmostAppChanged() {
        guard isActive, !isRecording, !isOpen else { return }
        let frontmost = deps.frontmostBundleID()
        let wanted = settings.shortcuts.reduce(into: [UUID: KeyCombo]()) { result, shortcut in
            result[shortcut.id] = shortcut.effectiveCombo(frontmost: frontmost)
        }
        guard wanted != registered else { return }
        applySettings(settings)
    }

    private func unregister() {
        hotKeys = []
        registered = [:]
        deps.symbolic.restoreAll()
    }

    // MARK: Opening

    /// `combo`: the combination that fired (the exception one in an exception app), so holding its modifiers
    /// and pressing its key again move the selection.
    private func shortcutPressed(id: UUID, combo: KeyCombo, reverse: Bool) {
        guard var shortcut = settings.shortcuts.first(where: { $0.id == id }) else { return }
        shortcut.combo = combo
        shortcutPressed(shortcut, reverse: reverse)
    }

    func shortcutPressed(_ pressed: SwitcherShortcut, reverse: Bool) {
        guard isActive else { return }
        if isOpen, shortcut?.id == pressed.id {
            move(reverse ? -1 : 1)
            return
        }
        if isOpen { close() }
        let modifiers = (pressed.combo?.modifiers ?? 0) & Self.modifierMask
        open(pressed, mode: modifiers == 0 ? .sticky : .held(modifiers: modifiers), reverse: reverse)
    }

    /// A swipe opens a shortcut's list that stays until Enter, a click or Esc.
    func openSticky(shortcutID: UUID) {
        guard isActive, let shortcut = settings.shortcuts.first(where: { $0.id == shortcutID }) else { return }
        if isOpen { close() }
        open(shortcut, mode: .sticky, reverse: false)
    }

    private func open(_ opened: SwitcherShortcut, mode newMode: Mode, reverse: Bool) {
        shortcut = opened
        mode = newMode
        isOpen = true
        loaded = false
        releasedWhileLoading = false
        pendingMoves = 0
        query = ""
        isSearching = false
        columns = 1
        // The previous list must not be acted on while this one loads.
        rows = []
        allRows = []
        selection = SwitcherSelection(count: 0, start: 0)
        // Without the keyboard tap the release of ⌘ is never seen: the list waits for Enter, a click or Esc.
        if !deps.setKeyTap(true), case .held = newMode { mode = .sticky }
        session += 1
        let mine = session
        pointerAtOpen = deps.pointerLocation()
        if let cached = deps.cachedWindows() {
            apply(cached)
            finishLoading(reverse: reverse)
        }
        // A fresh list follows: it fills the rows if nothing was cached, else updates them in place.
        loadTask = Task { [weak self] in
            guard let self else { return }
            let fresh = await deps.refreshWindows()
            guard isOpen, session == mine else { return }
            if loaded {
                apply(fresh, keepingSelection: true)
            } else {
                apply(fresh)
                finishLoading(reverse: reverse)
            }
        }
    }

    /// The rows are there: select, then switch at once (quick tap) or show the panel.
    private func finishLoading(reverse: Bool) {
        loaded = true
        guard !allRows.isEmpty else { return close() }
        let start = reverse ? rows.count - 1 : min(1, rows.count - 1)
        selection = SwitcherSelection(count: rows.count, start: start)
        if pendingMoves != 0 { selection.move(pendingMoves, count: rows.count) }
        if case .held(let required) = mode,
           releasedWhileLoading || deps.modifiersHeld() & required != required {
            if settings.quickSwitch { return commit() }
            mode = .sticky
        }
        let listed = rows.map { "\($0.appName)#\($0.id)\($0.isMinimized ? "(min)" : "")" }.joined(separator: ", ")
        Self.log.info("Switcher open: \(listed, privacy: .public)")
        deps.present()
    }

    /// Builds the rows for the open shortcut and applies the search.
    private func apply(_ windows: [SwitcherWindow], keepingSelection: Bool = false) {
        guard let shortcut else { return }
        let selected = selectedRow?.id
        allRows = SwitcherList.build(windows, shortcut: shortcut, settings: settings, context: deps.context())
        applySearch()
        if keepingSelection, let selected, let index = rows.firstIndex(where: { $0.id == selected }) {
            selection = SwitcherSelection(count: rows.count, start: index)
        }
    }

    private func applySearch() {
        rows = SwitcherSearch.filter(allRows, query: query)
        selection.clamp(count: rows.count)
    }

    // MARK: Keys

    /// True when the key was used (the tap then swallows it).
    func key(_ key: SwitcherKey) -> Bool {
        guard isOpen else { return false }
        // Until the list is there, only moves are remembered; nothing acts on a window yet.
        if !loaded {
            if case .tab(let shift) = key { move(shift ? -1 : 1) }
            return true
        }
        switch key {
        case .tab(let shift): move(shift ? -1 : 1)
        case .left: move(-1)
        case .right: move(1)
        case .up: moveRow(-1)
        case .down: moveRow(1)
        case .enter: commit()
        case .escape:
            if query.isEmpty {
                cancel()
            } else {
                setQuery("")
            }
        case .backspace:
            if !query.isEmpty { setQuery(String(query.dropLast())) }
        case .slash:
            if isSearching { setQuery(query + "/") } else { startSearch() }
        case .character(let text):
            guard mode == .sticky else { return true }
            startSearch()
            setQuery(query + text)
        case .command(let character):
            if let action = WindowAction(character), let row = selectedRow { perform(action, on: row) }
        }
        return true
    }

    /// The keyboard tap reports the modifiers held after each change.
    func modifiersChanged(_ held: UInt32) {
        guard isOpen, case .held(let required) = mode, held & required != required else { return }
        if loaded {
            commit()
        } else {
            releasedWhileLoading = true
        }
    }

    private func startSearch() {
        mode = .sticky
        guard !isSearching else { return }
        isSearching = true
        deps.searchStarted()
    }

    /// The text field changed the query.
    func setSearchText(_ text: String) {
        guard text != query else { return }
        setQuery(text)
    }

    /// Typing selects the best match.
    private func setQuery(_ text: String) {
        query = text
        applySearch()
        selection = SwitcherSelection(count: rows.count, start: 0)
    }

    /// ↑↓ move by a row in the thumbnail grid, by one in the list.
    private func moveRow(_ delta: Int) {
        guard columns > 1, loaded else { return move(delta) }
        selection.moveRow(delta, columns: columns, count: rows.count)
    }

    private func move(_ delta: Int) {
        guard loaded else { return pendingMoves += delta }
        selection.move(delta, count: rows.count)
    }

    private func perform(_ action: WindowAction, on row: SwitcherWindow) {
        deps.act(action, row)
        let mine = session
        loadTask = Task { [weak self] in
            guard let self else { return }
            let fresh = await deps.refreshWindows()
            guard isOpen, session == mine else { return }
            apply(fresh, keepingSelection: true)
        }
    }

    // MARK: Mouse

    /// The pointer moved over a row. The panel opens under a resting pointer, so the row beneath it only takes
    /// the selection once the mouse has actually moved.
    func hover(row: Int) {
        guard rows.indices.contains(row), deps.pointerLocation() != pointerAtOpen else { return }
        selection = SwitcherSelection(count: rows.count, start: row)
    }

    /// A click is deliberate: it always picks its row.
    func click(row: Int) {
        guard rows.indices.contains(row) else { return }
        selection = SwitcherSelection(count: rows.count, start: row)
        commit()
    }

    func act(_ action: WindowAction, row: Int) {
        guard rows.indices.contains(row) else { return }
        perform(action, on: rows[row])
    }

    // MARK: Closing

    func commit() {
        guard isOpen else { return }
        let row = selectedRow
        close()
        if let row {
            Self.log.info("Switcher commit: \(row.appName, privacy: .public)#\(row.id) visible \(row.desktopVisible)")
            deps.focus(row)
        }
    }

    func cancel() {
        guard isOpen else { return }
        close()
    }

    private func close() {
        isOpen = false
        loadTask?.cancel()
        _ = deps.setKeyTap(false)
        deps.dismiss()
        query = ""
        isSearching = false
        searchFieldActive = false
        // The chosen window's app is in front now (or soon): it may be an exception app.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            self?.frontmostAppChanged()
        }
    }
}
