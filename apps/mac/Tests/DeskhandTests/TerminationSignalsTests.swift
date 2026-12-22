import Foundation
import Testing
@testable import DeskhandApp

@MainActor @Suite struct TerminationSignalsTests {
    /// With SIGUSR1 standing in for SIGTERM: the handler runs instead of the signal's default action.
    @Test func aSignalRunsTheHandler() async {
        let signals = TerminationSignals()
        await confirmation { handled in
            await withCheckedContinuation { continuation in
                signals.install([SIGUSR1]) {
                    handled()
                    continuation.resume()
                }
                kill(getpid(), SIGUSR1)
            }
        }
    }

    @Test func handlesTheSignalsThatEndAProcessPolitely() {
        #expect(TerminationSignals.handled == [SIGTERM, SIGINT, SIGHUP])
    }
}
