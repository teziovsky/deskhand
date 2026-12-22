import AppKit
import os
import Synchronization
import DeskhandCore

/// Windows by AeroSpace workspace, from its CLI. The list is kept in memory and refreshed in the background
/// (a query takes ~50 ms), so opening the switcher never waits for it.
final class AeroSpaceSource {
    typealias Runner = ([String]) async -> (status: Int32, output: String)

    static let bundleID = "bobko.aerospace"
    nonisolated static let cliPaths = ["/opt/homebrew/bin/aerospace", "/usr/local/bin/aerospace"]
    static let format = "%{window-id}\t%{workspace}\t%{workspace-is-visible}\t%{app-bundle-id}\t%{app-name}"
        + "\t%{window-title}"
    private static let log = Logger(subsystem: "com.teziovsky.deskhand", category: "Switcher")

    private let run: Runner
    private(set) var cached: [SwitcherWindow]?
    private var generation = 0

    init(run: @escaping Runner = AeroSpaceSource.cli) {
        self.run = run
    }

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    /// Several events at once (a workspace change moves many windows) make one query, 50 ms later.
    func refresh() {
        generation += 1
        let mine = generation
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(50))
            guard let self, mine == generation else { return }
            _ = await fetch()
        }
    }

    /// The cached list, or a fresh query when there is none yet.
    func windowsNow() async -> [SwitcherWindow]? {
        if let cached { return cached }
        return await fetch()
    }

    /// Queries AeroSpace; a failed query keeps the last list.
    @discardableResult
    func fetch() async -> [SwitcherWindow]? {
        let (status, output) = await run(["list-windows", "--all", "--format", Self.format])
        guard status == 0 else {
            Self.log.error("aerospace list-windows failed (\(status))")
            return nil
        }
        let windows = Self.parse(output)
        cached = windows
        return windows
    }

    func clear() {
        generation += 1
        cached = nil
    }

    /// One line per window in `format`; a title may itself contain tabs.
    static func parse(_ output: String) -> [SwitcherWindow] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard fields.count >= 6, let id = UInt32(fields[0]) else { return nil }
            let visible = fields[2] == "true"
            return SwitcherWindow(
                id: id, pid: 0, bundleID: fields[3], appName: fields[4],
                title: fields[5...].joined(separator: "\t"), desktop: fields[1], desktopVisible: visible,
                isOnScreen: visible)
        }
    }

    /// AeroSpace answers in milliseconds; a CLI still running after this is stuck (its server is not answering).
    nonisolated static let cliTimeout: Duration = .seconds(3)
    /// The status reported for a command stopped at the timeout (as `timeout(1)` does).
    nonisolated static let timedOutStatus: Int32 = 124

    /// Runs the CLI off the main thread.
    nonisolated static func cli(_ arguments: [String]) async -> (status: Int32, output: String) {
        guard let path = cliPaths.first(where: FileManager.default.isExecutableFile) else { return (127, "") }
        return await run(URL(fileURLWithPath: path), arguments, timeout: cliTimeout)
    }

    /// Runs a command and collects its output. Always returns: the output is read while the command runs
    /// (a full pipe would block it for ever), and a command still running at `timeout` is stopped.
    nonisolated static func run(
        _ executable: URL, _ arguments: [String], timeout: Duration
    ) async -> (status: Int32, output: String) {
        await withCheckedContinuation { continuation in
            let pending = Mutex<CheckedContinuation<(status: Int32, output: String), Never>?>(continuation)
            let resume: @Sendable (Int32, String) -> Void = { status, output in
                pending.withLock { waiting in
                    waiting?.resume(returning: (status, output))
                    waiting = nil
                }
            }
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            process.environment = ProcessLauncher.childEnvironment()
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            let output = Mutex(Data())
            let read = DispatchGroup()
            read.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                output.withLock { $0 = data }
                read.leave()
            }
            process.terminationHandler = { finished in
                // The reader ends with the command; a child of it holding the pipe open must not hold this.
                _ = read.wait(timeout: .now() + 1)
                let text = String(bytes: output.withLock { $0 }, encoding: .utf8) ?? ""
                resume(finished.terminationStatus, text)
            }
            do {
                try process.run()
            } catch {
                // Nothing will write: closing our end lets the reader finish.
                try? pipe.fileHandleForWriting.close()
                resume(126, "")
                return
            }
            let seconds = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) {
                guard process.isRunning else { return }
                process.terminate()
                resume(timedOutStatus, "")
            }
        }
    }
}
