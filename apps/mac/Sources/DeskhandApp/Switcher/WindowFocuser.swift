import AppKit
import os
import DeskhandCore

/// How a chosen row is brought forward.
enum FocusPlan: Equatable {
    /// No window to address: reopen the app (Dock click).
    case reopen
    /// Raise the window through Accessibility; if it cannot be found, reopen the app.
    case directElseReopen
    /// Minimized or not on screen (e.g. behind a full-screen app's Space): raise it, then reopen its app so macOS
    /// switches to the Space where it is.
    case raiseThenReopen
    /// A window on an AeroSpace workspace not shown: AeroSpace (or the user's command) switches to it.
    case aerospaceCommand

    static func plan(_ row: SwitcherWindow, usesAeroSpace: Bool) -> FocusPlan {
        if row.isWindowlessApp { return .reopen }
        if usesAeroSpace, !row.desktopVisible, !row.isMinimized { return .aerospaceCommand }
        if row.isMinimized || !row.isOnScreen { return .raiseThenReopen }
        return .directElseReopen
    }
}

/// Brings the chosen window forward and runs the list's window actions.
struct WindowFocuser {
    let settings: () -> SwitcherSettings
    let usesAeroSpace: () -> Bool

    func focus(_ row: SwitcherWindow) {
        let pid = row.pid
        let plan = FocusPlan.plan(row, usesAeroSpace: usesAeroSpace())
        // This app's own window (the settings): AppKit on the main thread, never Accessibility from a task.
        if pid == ProcessInfo.processInfo.processIdentifier, plan == .directElseReopen || plan == .raiseThenReopen {
            Self.focusOwnWindow(id: row.id)
            return
        }
        switch plan {
        case .reopen:
            Self.reopen(pid: pid)
        case .aerospaceCommand:
            focusWithAeroSpace(row)
        case .raiseThenReopen:
            let id = row.id
            Task.detached(priority: .high) {
                _ = AXWindows.bringForward(pid: pid, id: id)
                await MainActor.run { Self.reopen(pid: pid) }
            }
        case .directElseReopen:
            // Off the main thread: a slow app's Accessibility answer must not hold ⌘⇥ (AeroSpace follows the
            // focus change). A window AX cannot reach (behind a full-screen app, on another Space) is reached by
            // reopening its app, as the Dock does.
            let id = row.id
            Task.detached(priority: .high) {
                let found = AXWindows.bringForward(pid: pid, id: id)
                await MainActor.run {
                    if found {
                        NSRunningApplication(processIdentifier: pid)?.activate()
                    } else {
                        Self.reopen(pid: pid)
                    }
                }
            }
        }
    }

    static func focusOwnWindow(id: UInt32) {
        NSApp.activate()
        guard let window = NSApp.windows.first(where: { $0.windowNumber == Int(id) }) else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    /// Like clicking the app in the Dock: macOS goes to the Space with its window and brings back a minimized one.
    static func reopen(pid: pid_t) {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        guard let url = app.bundleURL else {
            app.activate()
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    private func focusWithAeroSpace(_ row: SwitcherWindow) {
        let cli = AeroSpaceSource.cliPaths.first(where: FileManager.default.isExecutableFile)
        if row.desktopVisible, let cli {
            ProcessLauncher.run(URL(fileURLWithPath: cli), ["focus", "--window-id", String(row.id)])
        } else {
            // Another workspace: the user's own command can do more than AeroSpace's (e.g. switch two screens).
            let command = settings().aerospaceFocusCommand.flatMap { $0.isEmpty ? nil : $0 }
                ?? SwitcherSettings.defaultFocusCommand
            ProcessLauncher.runInShell(command.replacingOccurrences(of: "{id}", with: String(row.id)))
        }
    }

    func act(_ action: WindowAction, _ row: SwitcherWindow) {
        let app = NSRunningApplication(processIdentifier: row.pid)
        switch action {
        case .hide: app?.hide()
        case .quit: app?.terminate()
        case .close, .minimize, .fullScreen:
            guard !row.isWindowlessApp, let window = AXWindows.window(pid: row.pid, id: row.id) else { return }
            switch action {
            case .close: AXWindows.close(window)
            case .minimize: AXWindows.setMinimized(window, true)
            default: AXWindows.toggleFullScreen(window)
            }
        }
    }
}
