import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class ModuleSwitchboardTests {
    private var log: [String] = []

    private func makeBoard() -> ModuleSwitchboard {
        var modules: [AppModule: ModuleSwitchboard.Module] = [:]
        for module in [AppModule.mouse, .displays, .shelf] {
            modules[module] = .init(
                start: { [unowned self] in log.append("start \(module.rawValue)") },
                stop: { [unowned self] in log.append("stop \(module.rawValue)") })
        }
        return ModuleSwitchboard(modules: modules)
    }

    @Test func firstApplyStartsOnlyEnabled() {
        var settings = AppSettings()
        settings.setEnabled(.shelf, false)
        makeBoard().apply(settings)
        #expect(log.sorted() == ["start displays", "start mouse"])
    }

    @Test func applyIsIdempotent() {
        let board = makeBoard()
        board.apply(AppSettings())
        board.apply(AppSettings())
        #expect(log.filter { $0 == "start mouse" }.count == 1)
    }

    @Test func turningOffStopsOnce() {
        let board = makeBoard()
        board.apply(AppSettings())
        log.removeAll()
        var off = AppSettings()
        off.setEnabled(.mouse, false)
        board.apply(off)
        board.apply(off)
        #expect(log == ["stop mouse"])
        #expect(!board.isRunning(.mouse))
        board.apply(AppSettings())
        #expect(log == ["stop mouse", "start mouse"])
    }

    @Test func stopAllStopsRunning() {
        let board = makeBoard()
        var settings = AppSettings()
        settings.setEnabled(.displays, false)
        board.apply(settings)
        log.removeAll()
        board.stopAll()
        #expect(log.sorted() == ["stop mouse", "stop shelf"])
    }
}
