import Foundation
import os
import DeskhandCore

/// Borrows macOS's own window shortcuts (⌘⇥ app switcher, ⌘` next window) so the switcher can register
/// them, and always gives them back. What it turned off is written to UserDefaults first, so a launch after
/// a crash restores them before anything else.
final class SymbolicHotKeys {
    struct Backend {
        var setEnabled: (Int32, Bool) -> Bool
        var isEnabled: (Int32) -> Bool
    }

    static let ledgerKey = "switcherDisabledSymbolicHotKeys"
    private static let log = Logger(subsystem: "com.teziovsky.deskhand", category: "Switcher")

    private let backend: Backend
    private let defaults: UserDefaults

    init(backend: Backend, defaults: UserDefaults = .standard) {
        self.backend = backend
        self.defaults = defaults
    }

    static let live = SymbolicHotKeys(backend: .live ?? .unavailable)

    /// macOS's symbolic hot key ids for a combination (spike P1): ⌘⇥ = 1, ⌘⇧⇥ = 2, ⌘` (and ⌘⇧`) = 27.
    static func ids(for combo: KeyCombo) -> Set<Int32> {
        let modifiers = combo.modifiers & (KeyCombo.command | KeyCombo.shift | KeyCombo.option | KeyCombo.control)
        switch (combo.keyCode, modifiers) {
        case (48, KeyCombo.command): return [1]
        case (48, KeyCombo.command | KeyCombo.shift): return [2]
        case (50, KeyCombo.command), (50, KeyCombo.command | KeyCombo.shift): return [27]
        default: return []
        }
    }

    private var ledger: Set<Int32> {
        get { Set((defaults.array(forKey: Self.ledgerKey) as? [Int] ?? []).map(Int32.init)) }
        set {
            if newValue.isEmpty {
                defaults.removeObject(forKey: Self.ledgerKey)
            } else {
                defaults.set(newValue.sorted().map(Int.init), forKey: Self.ledgerKey)
            }
        }
    }

    /// Turns off those of `ids` that are on; ones the user turned off stay theirs.
    func disable(_ ids: Set<Int32>) {
        let toDisable = ids.subtracting(ledger).filter(backend.isEnabled)
        guard !toDisable.isEmpty else { return }
        ledger = ledger.union(toDisable)
        for id in toDisable.sorted() where !backend.setEnabled(id, false) {
            Self.log.error("Could not turn off macOS shortcut \(id)")
        }
    }

    /// Gives back some of what this app turned off (a shortcut that could not be registered after all).
    func restore(_ ids: Set<Int32>) {
        let mine = ids.intersection(ledger)
        guard !mine.isEmpty else { return }
        for id in mine.sorted() where !backend.setEnabled(id, true) {
            Self.log.error("Could not turn macOS shortcut \(id) back on")
        }
        ledger = ledger.subtracting(mine)
    }

    /// Gives back everything this app turned off.
    func restoreAll() {
        let ids = ledger
        guard !ids.isEmpty else { return }
        for id in ids.sorted() where !backend.setEnabled(id, true) {
            Self.log.error("Could not turn macOS shortcut \(id) back on")
        }
        ledger = []
    }

    /// At launch: whatever a previous run (crashed or killed) left off goes back on.
    func restoreLedger() {
        restoreAll()
    }
}

extension SymbolicHotKeys.Backend {
    private typealias SetEnabled = @convention(c) (Int32, Bool) -> Int32
    private typealias IsEnabled = @convention(c) (Int32) -> Bool

    /// Private CoreGraphics calls (as AltTab uses); nil if this macOS no longer has them.
    static let live: SymbolicHotKeys.Backend? = {
        let handle = dlopen(nil, RTLD_NOW)
        guard let set = dlsym(handle, "CGSSetSymbolicHotKeyEnabled"),
              let get = dlsym(handle, "CGSIsSymbolicHotKeyEnabled") else { return nil }
        let setEnabled = unsafeBitCast(set, to: SetEnabled.self)
        let isEnabled = unsafeBitCast(get, to: IsEnabled.self)
        return .init(setEnabled: { setEnabled($0, $1) == 0 }, isEnabled: { isEnabled($0) })
    }()

    static let unavailable = SymbolicHotKeys.Backend(setEnabled: { _, _ in false }, isEnabled: { _ in false })
}
