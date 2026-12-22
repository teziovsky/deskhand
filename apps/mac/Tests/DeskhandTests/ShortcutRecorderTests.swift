import AppKit
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite struct ShortcutRecorderTests {
    @Test func recordsComboWithCarbonModifiers() {
        #expect(ShortcutCapture.handle(keyCode: 1, flags: [.control, .option, .command])
            == .record(KeyCombo(keyCode: 1, modifiers: KeyCombo.control | KeyCombo.option | KeyCombo.command)))
        #expect(ShortcutCapture.handle(keyCode: 49, flags: [.option, .shift])
            == .record(KeyCombo(keyCode: 49, modifiers: KeyCombo.option | KeyCombo.shift)))
    }

    @Test func recorderRejectsComboWithoutCommandControlOrOption() {
        #expect(ShortcutCapture.handle(keyCode: 1, flags: []) == .rejected)
        #expect(ShortcutCapture.handle(keyCode: 1, flags: [.shift]) == .rejected)
    }

    @Test func recorderEscapeCancels() {
        #expect(ShortcutCapture.handle(keyCode: 53, flags: []) == .cancel)
    }

    @Test func deleteClears() {
        #expect(ShortcutCapture.handle(keyCode: 51, flags: []) == .clear)
    }

    @Test func functionKeysNeedNoModifier() {
        #expect(ShortcutCapture.handle(keyCode: 111, flags: []) == .record(KeyCombo(keyCode: 111, modifiers: 0)))
    }

    /// Closing the settings window does not run the view's `onDisappear`: the recording ends by itself.
    @Test(arguments: ShortcutRecordingSession.interruptions)
    func recordingEndsWhenItsWindowGoesAway(_ name: Notification.Name) {
        let session = ShortcutRecordingSession()
        var interrupted = 0
        session.start(onKey: { _ in }, onInterrupt: {
            interrupted += 1
            session.stop()
        })
        #expect(session.isRunning)
        NotificationCenter.default.post(name: name, object: nil)
        #expect(interrupted == 1)
        #expect(!session.isRunning)
        // Stopped: nothing listens any more.
        NotificationCenter.default.post(name: name, object: nil)
        #expect(interrupted == 1)
    }
}
