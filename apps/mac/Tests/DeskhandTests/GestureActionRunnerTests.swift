import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class GestureActionRunnerTests {
    private var processes: [(String, [String])] = []
    private var shortcuts: [KeyCombo] = []
    private var switchers: [UUID] = []

    private func makeRunner() -> GestureActionRunner {
        GestureActionRunner(hooks: .init(
            runProcess: { [unowned self] in processes.append(($0.path, $1)) },
            postShortcut: { [unowned self] in shortcuts.append($0) },
            showSwitcher: { [unowned self] in switchers.append($0) }))
    }

    @Test func runnerShellUsesLoginZsh() {
        makeRunner().run(.shell(command: "~/a.sh nav next"))
        #expect(processes.count == 1)
        #expect(processes.first?.0 == "/bin/zsh")
        #expect(processes.first?.1 == ["-lc", "~/a.sh nav next"])
    }

    @Test func runnerShortcutPostsCombo() {
        let combo = KeyCombo(keyCode: 49, modifiers: KeyCombo.control | KeyCombo.option)
        makeRunner().run(.shortcut(combo))
        #expect(shortcuts == [combo])
    }

    @Test func runnerSystemDoesNothing() {
        makeRunner().run(.system)
        #expect(processes.isEmpty && shortcuts.isEmpty && switchers.isEmpty)
    }

    @Test func emptyCommandDoesNothing() {
        makeRunner().run(.shell(command: "  "))
        #expect(processes.isEmpty)
    }
}
