import Foundation

/// Turns the signals that end a process politely (`kill`, a terminal's ⌃C, the session closing) into a
/// normal quit, so `applicationWillTerminate` runs: macOS gets its ⌘⇥ back and the pointer devices their
/// own values. Without this the default action kills the app on the spot. A crash is still only undone
/// by the next launch (`SymbolicHotKeys.restoreLedger`).
final class TerminationSignals {
    static let handled: [Int32] = [SIGTERM, SIGINT, SIGHUP]

    private var sources: [DispatchSourceSignal] = []

    func install(_ signals: [Int32] = TerminationSignals.handled, onSignal: @escaping @MainActor () -> Void) {
        for number in signals {
            // The default action must be off, or the process dies before the source sees the signal.
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { onSignal() } }
            source.resume()
            sources.append(source)
        }
    }
}
