import AppKit
import DeskhandCore

/// While the switcher is open: a keyboard tap that hands keys and modifier changes to the controller and
/// swallows the keys it uses. The open shortcut's own key passes through to its global hot key.
final class SwitcherKeyTap {
    private let controller: () -> SwitcherController?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    init(controller: @escaping () -> SwitcherController?) {
        self.controller = controller
    }

    /// Turns the tap on or off; it is created once and kept (creating it takes ~10 ms, too long for ⌘⇥).
    /// False when it cannot be created (no Accessibility permission).
    @discardableResult
    func setRunning(_ running: Bool) -> Bool {
        if running { return start() }
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        return true
    }

    /// Creates the tap switched off, so the first ⌘⇥ only has to turn it on.
    func prepare() {
        guard start(), let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
    }

    private func start() -> Bool {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: true)
            return true
        }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, _ in SwitcherKeyTap.handle(type, event) }, userInfo: nil)
        else { return false }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        Self.active = self
        return true
    }

    /// Module off: removes the tap.
    func invalidate() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        source = nil
    }

    private static weak var active: SwitcherKeyTap?

    nonisolated static func carbonModifiers(_ flags: CGEventFlags) -> UInt32 {
        var bits: UInt32 = 0
        if flags.contains(.maskCommand) { bits |= KeyCombo.command }
        if flags.contains(.maskShift) { bits |= KeyCombo.shift }
        if flags.contains(.maskAlternate) { bits |= KeyCombo.option }
        if flags.contains(.maskControl) { bits |= KeyCombo.control }
        return bits
    }

    /// Maps a key press; nil for keys the switcher ignores.
    nonisolated static func key(keyCode: Int64, flags: CGEventFlags, characters: String?) -> SwitcherKey? {
        let command = flags.contains(.maskCommand)
        switch keyCode {
        case 48: return .tab(shift: flags.contains(.maskShift))
        case 126: return .up
        case 125: return .down
        case 123: return .left
        case 124: return .right
        case 36, 76: return .enter
        case 53: return .escape
        case 51: return .backspace
        default:
            // "/" starts a search, with or without ⌘ (still held from ⌘⇥), on any keyboard layout.
            if characters == "/" || (keyCode == 44 && characters == nil) { return .slash }
            guard let characters = characters?.lowercased(), let first = characters.first,
                  !first.isWhitespace || first == " " else { return nil }
            return command ? .command(first) : .character(characters)
        }
    }

    /// While the panel's text field edits the search it takes the editing keys itself (⌘A, ⌘C/⌘V/⌘X, ⌘Z,
    /// ←→, ⌥⌫ …); the list keeps Esc, ↩, ↑↓, ⇥ and the window actions (⌘W/M/H/Q/F).
    nonisolated static func passesToSearchField(_ key: SwitcherKey) -> Bool {
        switch key {
        case .escape, .enter, .up, .down, .tab: false
        case .command(let character): WindowAction(character) == nil
        case .character, .backspace, .slash, .left, .right: true
        }
    }

    /// Runs on the main run loop (the tap's source is added there).
    private nonisolated static func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            MainActor.assumeIsolated {
                if let tap = active?.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            }
            return pass
        }
        let flags = event.flags
        let modifiers = carbonModifiers(flags)
        if type == .flagsChanged {
            MainActor.assumeIsolated { active?.controller()?.modifiersChanged(modifiers) }
            return pass
        }
        guard type == .keyDown else { return pass }
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let characters = NSEvent(cgEvent: event)?.charactersIgnoringModifiers
        let consumed = MainActor.assumeIsolated { () -> Bool in
            guard let controller = active?.controller(), controller.isOpen else { return false }
            // The shortcut's own key goes to its hot key (which moves the selection).
            if let combo = controller.shortcut?.combo, Int64(combo.keyCode) == keyCode,
               modifiers & ~KeyCombo.shift == combo.modifiers & ~KeyCombo.shift { return false }
            guard let key = key(keyCode: keyCode, flags: flags, characters: characters) else {
                // Unmapped keys (e.g. ⌥⌫, Home) still edit the field when it has the keyboard.
                return !controller.searchFieldActive
            }
            if controller.searchFieldActive, passesToSearchField(key) { return false }
            return controller.key(key)
        }
        return consumed ? nil : pass
    }
}
