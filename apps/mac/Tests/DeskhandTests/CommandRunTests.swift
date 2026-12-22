import Foundation
import Testing
@testable import DeskhandApp

/// `AeroSpaceSource.run`: the command behind every AeroSpace query must always come back.
@Suite struct CommandRunTests {
    private let shell = URL(fileURLWithPath: "/bin/sh")

    @Test func returnsStatusAndOutput() async {
        let result = await AeroSpaceSource.run(shell, ["-c", "printf hello; exit 3"], timeout: .seconds(5))
        #expect(result.status == 3)
        #expect(result.output == "hello")
    }

    /// More than a pipe holds (64 KB): reading only after the command ended used to block both for ever.
    @Test func outputLargerThanThePipeBufferArrivesWhole() async {
        let result = await AeroSpaceSource.run(
            shell, ["-c", "head -c 300000 /dev/zero | tr '\\0' 'a'"], timeout: .seconds(10))
        #expect(result.status == 0)
        #expect(result.output.count == 300_000)
    }

    @Test(.timeLimit(.minutes(1))) func aStuckCommandIsStoppedAtTheTimeout() async {
        let started = Date()
        let result = await AeroSpaceSource.run(shell, ["-c", "sleep 30"], timeout: .milliseconds(300))
        #expect(result.status == AeroSpaceSource.timedOutStatus)
        #expect(Date().timeIntervalSince(started) < 5)
    }

    @Test func aCommandThatCannotStartReports126() async {
        let result = await AeroSpaceSource.run(
            URL(fileURLWithPath: "/nonexistent/aerospace"), [], timeout: .seconds(1))
        #expect(result.status == 126)
    }
}
