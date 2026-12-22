import AppKit
import SwiftUI
import DeskhandCore

/// What one key press means while a shortcut is being recorded.
enum ShortcutCapture: Equatable {
    case record(KeyCombo)
    /// Esc: stop recording, keep the old shortcut.
    case cancel
    /// ⌫: remove the shortcut.
    case clear
    /// A plain key (or with ⇧ only) would fire while typing.
    case rejected

    private static let functionKeys: Set<UInt16> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]

    static func handle(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> ShortcutCapture {
        let flags = flags.intersection([.command, .option, .control, .shift])
        if flags.isEmpty, keyCode == 53 { return .cancel }
        if flags.isEmpty, keyCode == 51 || keyCode == 117 { return .clear }
        let hasTrigger = !flags.isDisjoint(with: [.command, .option, .control])
        guard hasTrigger || functionKeys.contains(keyCode) else { return .rejected }
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= KeyCombo.command }
        if flags.contains(.shift) { modifiers |= KeyCombo.shift }
        if flags.contains(.option) { modifiers |= KeyCombo.option }
        if flags.contains(.control) { modifiers |= KeyCombo.control }
        return .record(KeyCombo(keyCode: UInt32(keyCode), modifiers: modifiers))
    }
}

/// The keys of one recording. It ends by itself when its window closes or stops being the key window, or
/// the app goes to the back: the view's `onDisappear` does not run for a window that is only closed, and a
/// recording left on would keep every key press and leave the window switcher's shortcuts switched off.
final class ShortcutRecordingSession {
    nonisolated static let interruptions: [Notification.Name] = [
        NSWindow.willCloseNotification, NSWindow.didResignKeyNotification,
        NSApplication.didResignActiveNotification
    ]

    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var onInterrupt: () -> Void = {}

    var isRunning: Bool { !observers.isEmpty }

    /// - Parameters:
    ///   - onKey: every key press while recording (the press itself is swallowed).
    ///   - onInterrupt: the window went away; the owner stops the recording.
    func start(onKey: @escaping (NSEvent) -> Void, onInterrupt: @escaping () -> Void) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            onKey(event)
            return nil
        }
        self.onInterrupt = onInterrupt
        observers = Self.interruptions.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onInterrupt() }
            }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        onInterrupt = {}
    }

    isolated deinit { stop() }
}

/// A button that shows the shortcut and records the next key combination when clicked.
struct ShortcutRecorder: View {
    @Binding var combo: KeyCombo?
    /// Told when recording starts and stops (the window switcher lets go of ⌘⇥ meanwhile).
    var onRecordingChanged: (Bool) -> Void = { _ in }
    @State private var recording = false
    @State private var session = ShortcutRecordingSession()

    var body: some View {
        Button(action: toggleRecording) {
            Group {
                if recording {
                    Text("Type the shortcut…", bundle: .module)
                } else if let combo {
                    Text(verbatim: combo.displayString)
                } else {
                    Text("Record Shortcut", bundle: .module)
                }
            }
            .frame(minWidth: 120)
        }
        .help(Text("Esc cancels, ⌫ removes the shortcut.", bundle: .module))
        .onDisappear(perform: stopRecording)
    }

    private func toggleRecording() {
        if recording { stopRecording() } else { startRecording() }
    }

    private func startRecording() {
        recording = true
        onRecordingChanged(true)
        session.start(
            onKey: { event in
                switch ShortcutCapture.handle(keyCode: event.keyCode, flags: event.modifierFlags) {
                case .record(let new):
                    combo = new
                    stopRecording()
                case .clear:
                    combo = nil
                    stopRecording()
                case .cancel:
                    stopRecording()
                case .rejected:
                    NSSound.beep()
                }
            },
            onInterrupt: stopRecording)
    }

    private func stopRecording() {
        let wasRecording = recording
        recording = false
        session.stop()
        if wasRecording { onRecordingChanged(false) }
    }
}
