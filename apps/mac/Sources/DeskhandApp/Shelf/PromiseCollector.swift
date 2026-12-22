import Foundation
import Synchronization

/// Gathers promised files as their source app writes them and finishes exactly once: when every expected
/// file came (or failed), or at the timeout with what came so far. A source may call back more often than
/// announced (several files behind one promise) or never; neither may crash or wait for ever.
nonisolated final class PromiseCollector: Sendable {
    private struct State {
        var urls: [URL] = []
        var arrived = 0
        var expected: Int?
        var finished = false
    }

    private let state = Mutex(State())
    private let finish: @Sendable ([URL]) -> Void

    /// - Parameter finish: runs once, on whichever thread completed the set.
    init(finish: @escaping @Sendable ([URL]) -> Void) {
        self.finish = finish
    }

    /// One callback from the source: the written file, or nil when it failed.
    func arrived(_ url: URL?) {
        complete { state in
            state.arrived += 1
            if let url { state.urls.append(url) }
            return state.expected.map { state.arrived >= $0 } ?? false
        }
    }

    /// Every receiver was asked; `count` callbacks are due in total.
    func expect(_ count: Int) {
        complete { state in
            state.expected = count
            return state.arrived >= count
        }
    }

    /// The source took too long: go on with the files that came.
    func timeOut() {
        complete { _ in true }
    }

    private func complete(_ update: (inout State) -> Bool) {
        let urls = state.withLock { state -> [URL]? in
            guard !state.finished, update(&state) else { return nil }
            state.finished = true
            return state.urls
        }
        if let urls { finish(urls) }
    }
}
