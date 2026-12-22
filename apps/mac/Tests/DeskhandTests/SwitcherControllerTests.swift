import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class SwitcherControllerTests {
    private var windows: [SwitcherWindow] = []
    private var held: UInt32 = KeyCombo.command
    private var focused: [UInt32] = []
    private var actions: [(WindowAction, UInt32)] = []
    private var presented = 0
    private var dismissed = 0
    private var registered: [KeyCombo: () -> Void] = [:]
    private var symbolicCalls: [(Int32, Bool)] = []
    private var symbolicState: [Int32: Bool] = [1: true, 2: true, 27: true]
    private let defaults = UserDefaults(suiteName: "SwitcherControllerTests-\(UUID().uuidString)")!
    private var loadDelay: Duration?
    /// The catalog's list in memory (nil: nothing cached yet, the first open waits for a refresh).
    private var cache: [SwitcherWindow]?
    private var refreshes = 0
    private var pointer = CGPoint(x: 100, y: 100)
    private var keyTapWorks = true
    private var frontmost: String? = "com.apple.Safari"

    private func window(_ id: UInt32, _ app: String, _ title: String = "") -> SwitcherWindow {
        SwitcherWindow(id: id, pid: 1, bundleID: app, appName: app, title: title)
    }

    private func make(settings: SwitcherSettings = SwitcherSettings()) -> SwitcherController {
        windows = [window(1, "Ghostty"), window(2, "Safari"), window(3, "Slack"), window(4, "Zed")]
        let symbolic = SymbolicHotKeys(backend: .init(
            setEnabled: { [unowned self] id, on in
                symbolicCalls.append((id, on))
                symbolicState[id] = on
                return true
            },
            isEnabled: { [unowned self] in symbolicState[$0] ?? false }), defaults: defaults)
        let controller = SwitcherController(deps: .init(
            cachedWindows: { [weak self] in self?.cache },
            // Weak: a background refresh may still run after the test object is gone.
            refreshWindows: { [weak self] in
                guard let self else { return [] }
                refreshes += 1
                if let loadDelay { try? await Task.sleep(for: loadDelay) }
                return windows
            },
            context: { [unowned self] in
                SwitcherContext(activeBundleID: "Ghostty", pointerScreenID: nil, activeWindowScreenID: nil,
                                mru: windows.map(\.id), appActivationOrder: [])
            },
            focus: { [unowned self] in focused.append($0.id) },
            act: { [unowned self] in actions.append(($0, $1.id)) },
            modifiersHeld: { [unowned self] in held },
            present: { [unowned self] in presented += 1 },
            dismiss: { [unowned self] in dismissed += 1 },
            setKeyTap: { [unowned self] _ in keyTapWorks },
            registerHotKey: { [unowned self] combo, action in
                registered[combo] = action
                return NSObject()
            },
            symbolic: symbolic,
            pointerLocation: { [weak self] in self?.pointer ?? .zero },
            frontmostBundleID: { [weak self] in self?.frontmost }))
        controller.applySettings(settings)
        return controller
    }

    private var visible: SwitcherShortcut { SwitcherShortcut.defaults[0] }

    private func open(_ controller: SwitcherController, reverse: Bool = false) async {
        controller.shortcutPressed(visible, reverse: reverse)
        await controller.loadTask?.value
    }

    @Test func registersShortcutsAndBorrowsSymbolicKeys() {
        _ = make()
        #expect(registered.keys.contains(KeyCombo(keyCode: 48, modifiers: KeyCombo.command)))
        #expect(registered.keys.contains(KeyCombo(keyCode: 48, modifiers: KeyCombo.command | KeyCombo.shift)))
        #expect(registered.keys.contains(KeyCombo(keyCode: 50, modifiers: KeyCombo.command)))
        #expect(symbolicState[1] == false && symbolicState[2] == false && symbolicState[27] == false)
    }

    // MARK: Exception apps

    private static let backtick = KeyCombo(keyCode: 50, modifiers: KeyCombo.command)
    private static let optionBacktick = KeyCombo(keyCode: 50, modifiers: KeyCombo.command | KeyCombo.option)

    private func settingsWithGhosttyException() -> SwitcherSettings {
        var settings = SwitcherSettings()
        settings.shortcuts[2].exceptionApps = [ExceptionApp(bundleID: "com.mitchellh.ghostty", name: "Ghostty")]
        settings.shortcuts[2].exceptionCombo = Self.optionBacktick
        return settings
    }

    @Test func exceptionAppGetsItsShortcutBack() {
        frontmost = "com.mitchellh.ghostty"
        _ = make(settings: settingsWithGhosttyException())
        #expect(registered[Self.backtick] == nil)
        #expect(registered[Self.optionBacktick] != nil)
        // macOS's own ⌘` stays off too, so the key reaches the app.
        #expect(symbolicState[27] == false)
    }

    @Test func frontmostChangeSwapsTheShortcut() {
        let controller = make(settings: settingsWithGhosttyException())
        #expect(registered[Self.backtick] != nil)
        registered = [:]
        frontmost = "com.mitchellh.ghostty"
        controller.frontmostAppChanged()
        #expect(registered[Self.backtick] == nil)
        #expect(registered[Self.optionBacktick] != nil)
        // Another exception-free app: back to ⌘`; the same app twice re-registers nothing.
        registered = [:]
        controller.frontmostAppChanged()
        #expect(registered.isEmpty)
        frontmost = "com.apple.Safari"
        controller.frontmostAppChanged()
        #expect(registered[Self.backtick] != nil)
        #expect(registered[Self.optionBacktick] == nil)
    }

    @Test func exceptionShortcutHeldCyclesWithItsOwnModifiers() async {
        frontmost = "com.mitchellh.ghostty"
        let controller = make(settings: settingsWithGhosttyException())
        held = KeyCombo.command | KeyCombo.option
        registered[Self.optionBacktick]?()
        await controller.loadTask?.value
        #expect(controller.isOpen)
        #expect(controller.shortcut?.combo == Self.optionBacktick)
        // While open, a front app change swaps nothing.
        registered = [:]
        frontmost = "com.apple.Safari"
        controller.frontmostAppChanged()
        #expect(registered.isEmpty)
    }

    @Test func quickTapSwitchesToPreviousWithoutPresenting() async {
        let controller = make()
        held = 0
        await open(controller)
        #expect(focused == [2])
        #expect(presented == 0)
        #expect(!controller.isOpen)
    }

    @Test func quickSwitchOffAlwaysPresents() async {
        var settings = SwitcherSettings()
        settings.quickSwitch = false
        let controller = make(settings: settings)
        held = 0
        await open(controller)
        #expect(focused.isEmpty)
        #expect(presented == 1)
        #expect(controller.isOpen)
    }

    @Test func heldReleaseCommitsSelection() async {
        let controller = make()
        await open(controller)
        #expect(presented == 1)
        #expect(controller.selectedRow?.id == 2)
        controller.shortcutPressed(visible, reverse: false)
        #expect(controller.selectedRow?.id == 3)
        controller.modifiersChanged(0)
        #expect(focused == [3])
        #expect(!controller.isOpen)
        #expect(dismissed == 1)
    }

    @Test func releasingOptionOfCmdOptTabCommits() async {
        let controller = make()
        held = KeyCombo.command | KeyCombo.option
        controller.shortcutPressed(SwitcherShortcut.defaults[1], reverse: false)
        await controller.loadTask?.value
        controller.modifiersChanged(KeyCombo.command)
        #expect(focused.count == 1)
    }

    @Test func tabAndShiftTabMoveWrapping() async {
        let controller = make()
        await open(controller, reverse: true)
        #expect(controller.selectedRow?.id == 4)
        controller.shortcutPressed(visible, reverse: false)
        #expect(controller.selectedRow?.id == 1)
        #expect(controller.key(.up))
        #expect(controller.selectedRow?.id == 4)
    }

    @Test func slashEntersStickySearch() async {
        let controller = make()
        await open(controller)
        #expect(controller.key(.slash))
        #expect(controller.key(.character("s")))
        #expect(controller.key(.character("a")))
        #expect(controller.query == "sa")
        #expect(controller.rows.first?.id == 2)
        #expect(!controller.rows.contains { $0.id == 1 || $0.id == 4 })
        controller.modifiersChanged(0)
        #expect(controller.isOpen)
        #expect(controller.key(.enter))
        #expect(focused == [2])
    }

    @Test func commandWClosesAndKeepsOpen() async {
        let controller = make()
        await open(controller)
        windows.removeAll { $0.id == 2 }
        #expect(controller.key(.command("w")))
        await controller.loadTask?.value
        #expect(actions.map(\.0) == [.close])
        #expect(actions.map(\.1) == [2])
        #expect(controller.isOpen)
        #expect(controller.rows.map(\.id) == [1, 3, 4])
    }

    @Test func escapeClearsQueryThenCloses() async {
        let controller = make()
        await open(controller)
        _ = controller.key(.slash)
        _ = controller.key(.character("z"))
        #expect(controller.key(.escape))
        #expect(controller.query.isEmpty)
        #expect(controller.isOpen)
        #expect(controller.key(.escape))
        #expect(!controller.isOpen)
        #expect(focused.isEmpty)
    }

    @Test func noModifierComboOpensSticky() async {
        var settings = SwitcherSettings()
        settings.shortcuts[0].combo = KeyCombo(keyCode: 79, modifiers: 0)
        let controller = make(settings: settings)
        held = 0
        controller.shortcutPressed(settings.shortcuts[0], reverse: false)
        await controller.loadTask?.value
        #expect(controller.isOpen)
        #expect(presented == 1)
        #expect(focused.isEmpty)
    }

    @Test func gestureOpensSticky() async {
        let controller = make()
        held = 0
        controller.openSticky(shortcutID: visible.id)
        await controller.loadTask?.value
        #expect(controller.isOpen && presented == 1)
        #expect(controller.key(.character("z")))
        #expect(controller.query == "z")
    }

    @Test func emptyListDoesNothing() async {
        let controller = make()
        windows = []
        await open(controller)
        #expect(!controller.isOpen)
        #expect(presented == 0 && focused.isEmpty)
    }

    @Test func commitOfVanishedWindowDoesNothing() async {
        let controller = make()
        await open(controller)
        windows = []
        _ = controller.key(.command("m"))
        await controller.loadTask?.value
        #expect(controller.rows.isEmpty)
        controller.commit()
        #expect(focused.isEmpty)
    }

    @Test func disableWhileOpenCloses() async {
        let controller = make()
        await open(controller)
        controller.stop()
        #expect(!controller.isOpen)
        #expect(dismissed == 1)
        #expect(symbolicState[1] == true && symbolicState[27] == true)
    }

    @Test func keysWhileLoadingDoNotActOnOldRows() async {
        let controller = make()
        await open(controller)
        controller.cancel()
        loadDelay = .milliseconds(80)
        controller.shortcutPressed(visible, reverse: false)
        #expect(controller.rows.isEmpty)
        #expect(controller.key(.command("w")))
        #expect(controller.key(.enter))
        #expect(actions.isEmpty)
        #expect(focused.isEmpty)
        await controller.loadTask?.value
        #expect(controller.isOpen)
    }

    @Test func swipeDoesNothingWhileModuleOff() async {
        let controller = make()
        controller.stop()
        controller.openSticky(shortcutID: visible.id)
        controller.shortcutPressed(visible, reverse: false)
        await controller.loadTask?.value
        #expect(!controller.isOpen)
        #expect(presented == 0)
    }

    @Test func withoutKeyTapHeldListBecomesSticky() async {
        keyTapWorks = false
        let controller = make()
        await open(controller)
        #expect(controller.isOpen)
        #expect(controller.isSticky)
        #expect(presented == 1)
    }

    /// ⌘⇥ must not wait for the window list: with a list in memory the panel shows (or the quick tap
    /// switches) before the slow refresh returns.
    @Test func openWithCacheIsImmediate() async {
        let controller = make()
        cache = windows
        loadDelay = .milliseconds(300)
        controller.shortcutPressed(visible, reverse: false)
        #expect(presented == 1)
        #expect(controller.selectedRow?.id == 2)
        // A fresh list is still read, in the background.
        for _ in 0..<20 where refreshes == 0 { await Task.yield() }
        #expect(refreshes == 1)
        controller.cancel()
        held = 0
        controller.shortcutPressed(visible, reverse: false)
        #expect(focused == [2])
    }

    @Test func refreshWhileOpenKeepsSelectedWindow() async {
        let controller = make()
        cache = windows
        controller.shortcutPressed(visible, reverse: false)
        #expect(controller.selectedRow?.id == 2)
        windows.insert(window(9, "Notes"), at: 0)
        await controller.loadTask?.value
        #expect(controller.rows.map(\.id).contains(9))
        #expect(controller.selectedRow?.id == 2)
    }

    /// The panel opens under a resting pointer: the row beneath it must not take the selection until the
    /// mouse actually moves (else a quick release switched back to the window it came from).
    @Test func hoverWithoutMovingKeepsSelection() async {
        let controller = make()
        await open(controller)
        #expect(controller.selectedRow?.id == 2)
        controller.hover(row: 0)
        #expect(controller.selectedRow?.id == 2)
        pointer = CGPoint(x: 140, y: 100)
        controller.hover(row: 0)
        #expect(controller.selectedRow?.id == 1)
    }

    @Test func clickCommitsRow() async {
        let controller = make()
        await open(controller)
        controller.click(row: 2)
        #expect(focused == [3])
    }
}

@Suite struct SwitcherKeyMappingTests {
    @Test func mapsKeys() {
        #expect(SwitcherKeyTap.key(keyCode: 48, flags: [.maskCommand, .maskShift], characters: "\t")
            == .tab(shift: true))
        #expect(SwitcherKeyTap.key(keyCode: 13, flags: .maskCommand, characters: "W") == .command("w"))
        #expect(SwitcherKeyTap.key(keyCode: 0, flags: [], characters: "a") == .character("a"))
        #expect(SwitcherKeyTap.key(keyCode: 44, flags: [], characters: "/") == .slash)
        // ⌘ is still held from ⌘⇥ when the user starts a search.
        #expect(SwitcherKeyTap.key(keyCode: 44, flags: .maskCommand, characters: "/") == .slash)
        // Other layouts put "/" on another key; the character decides.
        #expect(SwitcherKeyTap.key(keyCode: 26, flags: [.maskCommand, .maskShift], characters: "/") == .slash)
        #expect(SwitcherKeyTap.key(keyCode: 53, flags: .maskCommand, characters: nil) == .escape)
        #expect(SwitcherKeyTap.carbonModifiers([.maskCommand, .maskAlternate]) == KeyCombo.command | KeyCombo.option)
    }
}

@Suite struct SwitcherSearchFieldKeysTests {
    /// While the real text field edits the search, it gets the editing keys (letters, ⌫, ←→, ⌘A/C/V/X/Z …);
    /// the list keeps Esc, ↩, ↑↓, ⇥ and the window actions.
    @Test func editingKeysGoToTheFieldWhileSearching() {
        for key: SwitcherKey in [.character("a"), .backspace, .slash, .left, .right, .command("a"), .command("c"),
                                 .command("v"), .command("x"), .command("z")] {
            #expect(SwitcherKeyTap.passesToSearchField(key), "\(key)")
        }
        for key: SwitcherKey in [.escape, .enter, .up, .down, .tab(shift: false), .command("w"), .command("q"),
                                 .command("m"), .command("h"), .command("f")] {
            #expect(!SwitcherKeyTap.passesToSearchField(key), "\(key)")
        }
    }
}

extension SwitcherControllerTests {
    @Test func searchTextFromTheFieldFiltersAndSelectsBest() async {
        let controller = make()
        await open(controller)
        _ = controller.key(.slash)
        controller.setSearchText("sla")
        #expect(controller.query == "sla")
        #expect(controller.selectedRow?.id == 3)
        controller.setSearchText("")
        #expect(controller.rows.count == 4)
    }
}
