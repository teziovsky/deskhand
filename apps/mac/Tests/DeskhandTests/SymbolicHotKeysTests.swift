import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class SymbolicHotKeysTests {
    private var enabled: [Int32: Bool] = [1: true, 2: true, 27: true]
    private var calls: [(Int32, Bool)] = []
    private let defaults = UserDefaults(suiteName: "SymbolicHotKeysTests-\(UUID().uuidString)")!

    private func make() -> SymbolicHotKeys {
        SymbolicHotKeys(backend: .init(
            setEnabled: { [unowned self] id, on in
                calls.append((id, on))
                enabled[id] = on
                return true
            },
            isEnabled: { [unowned self] in enabled[$0] ?? false }), defaults: defaults)
    }

    @Test func idsForCombos() {
        #expect(SymbolicHotKeys.ids(for: KeyCombo(keyCode: 48, modifiers: KeyCombo.command)) == [1])
        #expect(SymbolicHotKeys.ids(for: KeyCombo(keyCode: 48, modifiers: KeyCombo.command | KeyCombo.shift)) == [2])
        #expect(SymbolicHotKeys.ids(for: KeyCombo(keyCode: 50, modifiers: KeyCombo.command)) == [27])
        #expect(SymbolicHotKeys.ids(for: KeyCombo(keyCode: 50, modifiers: KeyCombo.command | KeyCombo.shift)) == [27])
        #expect(SymbolicHotKeys.ids(for: KeyCombo(keyCode: 48, modifiers: KeyCombo.command | KeyCombo.option)).isEmpty)
    }

    @Test func disableRecordsThenDisables() {
        let keys = make()
        keys.disable([1, 2])
        #expect(enabled[1] == false && enabled[2] == false)
        #expect(Set(defaults.array(forKey: SymbolicHotKeys.ledgerKey) as? [Int] ?? []) == [1, 2])
    }

    @Test func alreadyDisabledByUserNotTouched() {
        enabled[27] = false
        let keys = make()
        keys.disable([27])
        #expect(calls.isEmpty)
        keys.restoreAll()
        #expect(enabled[27] == false)
    }

    @Test func restoreAllEnablesAndClears() {
        let keys = make()
        keys.disable([1])
        keys.restoreAll()
        #expect(enabled[1] == true)
        #expect((defaults.array(forKey: SymbolicHotKeys.ledgerKey) as? [Int] ?? []).isEmpty)
    }

    @Test func launchRestoresLedgerEntries() {
        defaults.set([1, 2], forKey: SymbolicHotKeys.ledgerKey)
        enabled[1] = false
        enabled[2] = false
        make().restoreLedger()
        #expect(enabled[1] == true && enabled[2] == true)
        #expect((defaults.array(forKey: SymbolicHotKeys.ledgerKey) as? [Int] ?? []).isEmpty)
    }
}
