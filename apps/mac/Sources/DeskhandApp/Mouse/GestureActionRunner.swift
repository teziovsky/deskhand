import AppKit
import os
import DeskhandCore

/// Does what a swipe was set to do: a shell command, a keyboard shortcut or the window switcher.
final class GestureActionRunner {
    struct Hooks {
        var runProcess: (URL, [String]) -> Void
        var postShortcut: (KeyCombo) -> Void
        var showSwitcher: (UUID) -> Void
    }

    private let hooks: Hooks

    init(hooks: Hooks = .live) {
        self.hooks = hooks
    }

    /// Settable after launch: the window switcher is built later than the mouse module.
    var showSwitcher: ((UUID) -> Void)?

    func run(_ action: GestureAction) {
        switch action {
        case .system:
            break
        case .shell(let command):
            guard !command.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            // A login shell, so `~`, PATH and the user's environment work as in a terminal.
            hooks.runProcess(URL(fileURLWithPath: "/bin/zsh"), ["-lc", command])
        case .shortcut(let combo):
            hooks.postShortcut(combo)
        case .switcher(let id):
            (showSwitcher ?? hooks.showSwitcher)(id)
        }
    }
}

extension GestureActionRunner.Hooks {
    static let live = GestureActionRunner.Hooks(
        runProcess: { ProcessLauncher.run($0, $1) },
        postShortcut: { combo in
            let flags = KeyComboFlags.cgFlags(combo.modifiers)
            for down in [true, false] {
                guard let event = CGEvent(
                    keyboardEventSource: nil, virtualKey: CGKeyCode(combo.keyCode), keyDown: down) else { continue }
                event.flags = flags
                event.post(tap: .cghidEventTap)
            }
        },
        showSwitcher: { _ in })
}

/// Carbon modifier bits (as `KeyCombo` stores them) to event flags.
enum KeyComboFlags {
    static func cgFlags(_ modifiers: UInt32) -> CGEventFlags {
        var flags: CGEventFlags = []
        if modifiers & KeyCombo.command != 0 { flags.insert(.maskCommand) }
        if modifiers & KeyCombo.shift != 0 { flags.insert(.maskShift) }
        if modifiers & KeyCombo.option != 0 { flags.insert(.maskAlternate) }
        if modifiers & KeyCombo.control != 0 { flags.insert(.maskControl) }
        return flags
    }
}
