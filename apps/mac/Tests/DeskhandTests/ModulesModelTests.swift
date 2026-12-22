import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class ModulesModelTests {
    private let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("ModulesModelTests-\(UUID().uuidString).json")
    private var stops: [AppModule] = []

    @Test func modelSaveAppliesAndPersists() throws {
        let store = SettingsStore(fileURL: url)
        try store.save(AppSettings())
        var modules: [AppModule: ModuleSwitchboard.Module] = [:]
        for module in AppModule.allCases {
            modules[module] = .init(start: {}, stop: { [unowned self] in stops.append(module) })
        }
        let board = ModuleSwitchboard(modules: modules)
        board.apply(store.settings)
        let model = ModulesModel(store: store, switchboard: board)
        #expect(model.isEnabled(.shelf))
        var changes = 0
        model.onChange = { changes += 1 }
        model.setEnabled(.shelf, false)
        #expect(changes == 1)
        #expect(!model.isEnabled(.shelf))
        #expect(stops == [.shelf])
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains(#""enabled" : false"#) || text.contains(#""enabled":false"#))
        #expect(model.saveError == nil)
    }
}
