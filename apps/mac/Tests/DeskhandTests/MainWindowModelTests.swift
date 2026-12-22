import Foundation
import SwiftUI
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor
struct MainWindowModelTests {
    @Test func sectionsInSidebarOrder() {
        #expect(MainWindowSection.allCases == [.general, .mouse, .displays, .shelf, .switcher, .layouts])
    }

    @Test func everySectionIsAvailable() {
        #expect(MainWindowSection.allCases.filter(\.isAvailable) == [.general, .mouse, .displays, .shelf, .switcher, .layouts])
    }

    @Test func displaysSectionSelectable() {
        let model = MainWindowModel()
        model.select(.displays)
        #expect(model.selection == .displays)
    }

    @Test func shelfIsSelectable() {
        let model = MainWindowModel()
        model.select(.shelf)
        #expect(model.selection == .shelf)
    }

    @Test func tileColors() {
        #expect(MainWindowSection.general.tileColor == Color(red: 0x8E / 255, green: 0x8E / 255, blue: 0x93 / 255))
        #expect(MainWindowSection.mouse.tileColor == Color(red: 0x0A / 255, green: 0x84 / 255, blue: 0xFF / 255))
        #expect(MainWindowSection.displays.tileColor == Color(red: 0x5E / 255, green: 0x5C / 255, blue: 0xE6 / 255))
        #expect(MainWindowSection.shelf.tileColor == Color(red: 0x30 / 255, green: 0xB0 / 255, blue: 0xC7 / 255))
    }
}

extension MainWindowModelTests {
    @Test func sectionsKnowTheirModule() {
        #expect(MainWindowSection.general.module == nil)
        #expect(MainWindowSection.mouse.module == .mouse)
        #expect(MainWindowSection.displays.module == .displays)
        #expect(MainWindowSection.shelf.module == .shelf)
    }

    @Test func sidebarMarksOffModules() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MainWindow-\(UUID().uuidString).json")
        let store = SettingsStore(fileURL: url)
        try store.save(AppSettings())
        let board = ModuleSwitchboard(modules: [.shelf: .init(start: {}, stop: {})])
        let modules = ModulesModel(store: store, switchboard: board)
        modules.setEnabled(.shelf, false)
        #expect(MainWindowSection.shelf.isOff(in: modules))
        #expect(!MainWindowSection.mouse.isOff(in: modules))
        #expect(!MainWindowSection.general.isOff(in: modules))
    }
}
