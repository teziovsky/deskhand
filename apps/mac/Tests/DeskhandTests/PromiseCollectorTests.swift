import Foundation
import Synchronization
import Testing
@testable import DeskhandApp

@Suite struct PromiseCollectorTests {
    private final class Results: Sendable {
        let calls = Mutex<[[URL]]>([])
    }

    private func collector() -> (PromiseCollector, Results) {
        let results = Results()
        return (PromiseCollector { urls in results.calls.withLock { $0.append(urls) } }, results)
    }

    private let first = URL(fileURLWithPath: "/tmp/a.png")
    private let second = URL(fileURLWithPath: "/tmp/b.png")

    @Test func finishesWhenEveryExpectedFileCame() {
        let (collector, results) = collector()
        collector.expect(2)
        collector.arrived(first)
        #expect(results.calls.withLock { $0 }.isEmpty)
        collector.arrived(second)
        #expect(results.calls.withLock { $0 } == [[first, second]])
    }

    /// A source that answers before every receiver was asked.
    @Test func filesBeforeTheCountAreKept() {
        let (collector, results) = collector()
        collector.arrived(first)
        #expect(results.calls.withLock { $0 }.isEmpty)
        collector.expect(1)
        #expect(results.calls.withLock { $0 } == [[first]])
    }

    /// Several files behind one promise: more callbacks than announced used to trap in `DispatchGroup`.
    @Test func extraCallbacksAreIgnored() {
        let (collector, results) = collector()
        collector.expect(1)
        collector.arrived(first)
        collector.arrived(second)
        collector.timeOut()
        #expect(results.calls.withLock { $0 } == [[first]])
    }

    @Test func aFailedFileStillCounts() {
        let (collector, results) = collector()
        collector.expect(2)
        collector.arrived(nil)
        collector.arrived(second)
        #expect(results.calls.withLock { $0 } == [[second]])
    }

    /// A source that never writes: the shelf goes on with what came.
    @Test func timeoutFinishesWithWhatCame() {
        let (collector, results) = collector()
        collector.expect(3)
        collector.arrived(first)
        collector.timeOut()
        collector.arrived(second)
        #expect(results.calls.withLock { $0 } == [[first]])
    }
}
