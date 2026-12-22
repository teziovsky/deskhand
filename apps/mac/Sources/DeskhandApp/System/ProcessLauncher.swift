import Foundation
import os
import Synchronization

/// Starts a command without waiting for it; a failure goes to the log.
enum ProcessLauncher {
    nonisolated private static let log = Logger(subsystem: "com.teziovsky.deskhand", category: "Commands")
    /// Bytes of a failed command's standard error that go to the log.
    nonisolated static let messageLimit = 1000

    nonisolated static func run(
        _ executable: URL, _ arguments: [String],
        environment: [String: String] = ProcessInfo.processInfo.environment,
        onFailure: @escaping @Sendable (_ status: Int32, _ message: String) -> Void
    ) {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = childEnvironment(from: environment)
        process.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        process.standardError = errors
        let message = Mutex(Data())
        let ended = DispatchGroup()
        ended.enter()
        // Read until every writer is gone, also past the limit and after the command itself: a full pipe would
        // block a child left running, and a closed one would kill it.
        errors.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                ended.leave()
                return
            }
            message.withLock { $0.append(data.prefix(messageLimit - $0.count)) }
        }
        process.terminationHandler = { finished in
            guard finished.terminationStatus != 0 else { return }
            // Usually immediate; a child left running keeps the pipe open and must not hold the report.
            _ = ended.wait(timeout: .now() + 1)
            let text = String(decoding: message.withLock { $0 }, as: UTF8.self)
            onFailure(finished.terminationStatus, text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        do {
            try process.run()
        } catch {
            // Nothing will write: closing our end lets the reader finish.
            try? errors.fileHandleForWriting.close()
            log.error("Command could not start: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func run(_ executable: URL, _ arguments: [String]) {
        let command = arguments.joined(separator: " ")
        run(executable, arguments) { status, message in
            log.error("Command failed (\(status)): \(command, privacy: .public): \(message, privacy: .public)")
        }
    }

    /// In a login shell, so `~`, PATH and the user's environment work as in a terminal.
    static func runInShell(_ command: String) {
        run(URL(fileURLWithPath: "/bin/zsh"), ["-lc", command])
    }

    /// The app's environment without AeroSpace's variables. Opened by AeroSpace (`open deskhand://…` in its config),
    /// the app inherits the window id of that moment, and once that window closes the `aerospace` CLI refuses
    /// every command that is given it.
    nonisolated static func childEnvironment(
        from environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        environment.filter { !$0.key.hasPrefix("AEROSPACE_") }
    }
}
