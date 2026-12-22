import Foundation
import Testing
@testable import DeskhandApp

@Suite struct ProcessLauncherTests {
    private func failure(
        of script: String, environment: [String: String] = [:]
    ) async -> (status: Int32, message: String) {
        await withCheckedContinuation { continuation in
            ProcessLauncher.run(
                URL(fileURLWithPath: "/bin/sh"), ["-c", script], environment: environment
            ) { continuation.resume(returning: ($0, $1)) }
        }
    }

    /// Opened by AeroSpace, the app inherits the window id of that moment; once that window closes, the
    /// `aerospace` CLI refuses every command that is given it.
    @Test func commandsDoNotInheritAeroSpaceVariables() async {
        let result = await failure(
            of: "exit $((10 + ${AEROSPACE_WINDOW_ID:-0} + ${AEROSPACE_WORKSPACE:-0} + ${KEPT:-0}))",
            environment: ["AEROSPACE_WINDOW_ID": "1", "AEROSPACE_WORKSPACE": "2", "KEPT": "4"])
        #expect(result.status == 14)
    }

    @Test func aFailureReportsWhatTheCommandPrintedToStandardError() async {
        let result = await failure(of: "echo 'Invalid <window-id>' >&2; exit 2")
        #expect(result.status == 2)
        #expect(result.message == "Invalid <window-id>")
    }

    /// More than a pipe holds (64 KB) must not block the command; the log gets only the beginning.
    @Test(.timeLimit(.minutes(1))) func aLongErrorIsCutAndDoesNotBlockTheCommand() async {
        let result = await failure(of: "head -c 300000 /dev/zero | tr '\\0' 'a' >&2; exit 5")
        #expect(result.status == 5)
        #expect(result.message.count == ProcessLauncher.messageLimit)
    }

    /// A script may leave a child running (`something &`) that holds standard error open.
    @Test(.timeLimit(.minutes(1))) func aChildLeftRunningDoesNotHoldTheReport() async {
        let started = Date()
        let result = await failure(of: "echo broken >&2; sleep 8 & exit 3")
        #expect(result.status == 3)
        #expect(result.message == "broken")
        #expect(Date().timeIntervalSince(started) < 5)
    }
}
