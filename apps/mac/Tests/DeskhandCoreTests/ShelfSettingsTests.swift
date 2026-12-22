import Foundation
import Testing
@testable import DeskhandCore

@Suite struct ShelfSettingsTests {
    @Test func defaultHasNoShortcut() {
        #expect(AppSettings.defaults.shelf.showHideShortcut == nil)
    }

    @Test func oldSettingsFileDecodes() throws {
        let json = #"{"general": {"language": "polish", "launchAtLogin": false}}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.shelf == ShelfSettings())
        #expect(settings.general.language == .polish)
    }

    @Test func shortcutRoundTrips() throws {
        var settings = AppSettings.defaults
        settings.shelf.showHideShortcut = KeyCombo(keyCode: 1, modifiers: KeyCombo.control | KeyCombo.option)
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(AppSettings.self, from: data).shelf == settings.shelf)
    }

    @Test func displayStringOrder() {
        let all = KeyCombo(keyCode: 1,
            modifiers: KeyCombo.command | KeyCombo.shift | KeyCombo.option | KeyCombo.control)
        #expect(all.displayString == "⌃⌥⇧⌘S")
        #expect(KeyCombo(keyCode: 49, modifiers: KeyCombo.option).displayString == "⌥Space")
        #expect(KeyCombo(keyCode: 111, modifiers: KeyCombo.command).displayString == "⌘F12")
        #expect(KeyCombo(keyCode: 126, modifiers: KeyCombo.control).displayString == "⌃↑")
        #expect(KeyCombo(keyCode: 18, modifiers: KeyCombo.command).displayString == "⌘1")
    }
}

@Suite struct ShelfPlacementSettingsTests {
    @Test func defaults() {
        let settings = ShelfSettings()
        #expect(settings.mode == .floating)
        #expect(settings.edge == .right)
        #expect(settings.appearWhileDragging == .dragStart)
        #expect(settings.floatingAnimation == .springPop)
        #expect(settings.itemStyle == .tiles)
        #expect(settings.floatingPosition == .topRight)
        #expect(settings.ignoredApps.isEmpty)
    }

    @Test func oldShelfSettingsDecode() throws {
        let json = #"{"showHideShortcut": {"keyCode": 1, "modifiers": 256}}"#
        let settings = try JSONDecoder().decode(ShelfSettings.self, from: Data(json.utf8))
        #expect(settings.showHideShortcut == KeyCombo(keyCode: 1, modifiers: 256))
        #expect(settings.mode == .floating)
        #expect(settings.ignoredApps.isEmpty)
    }

    @Test func optionsPerMode() {
        #expect(DragAppearance.options(for: .edge) == [.dragStart, .nearEdge, .never])
        #expect(DragAppearance.options(for: .floating) == [.dragStart, .atPointer, .never])
    }

    @Test func invalidChoiceMapsToDragStart() {
        #expect(DragAppearance.nearEdge.valid(for: .floating) == .dragStart)
        #expect(DragAppearance.atPointer.valid(for: .edge) == .dragStart)
        #expect(DragAppearance.never.valid(for: .edge) == .never)
    }
}

@Suite struct ShelfItemStyleTests {
    @Test func listStyleRoundTripsAndOldFilesAreTiles() throws {
        var settings = ShelfSettings()
        settings.itemStyle = .list
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(ShelfSettings.self, from: data).itemStyle == .list)
        #expect(try JSONDecoder().decode(ShelfSettings.self, from: Data("{}".utf8)).itemStyle == .tiles)
    }
}

/// What the app does on its own can be switched in Settings; defaults keep today's behaviour.
@Suite struct ConfigurableBehaviourTests {
    @Test func defaultsKeepTodaysBehaviour() throws {
        for settings in [ShelfSettings(), try JSONDecoder().decode(ShelfSettings.self, from: Data("{}".utf8))] {
            #expect(settings.followPointerScreen)
            #expect(settings.notchDrop)
            #expect(settings.menuBarIconDrop)
            #expect(settings.hideEmptyOnPointerLeave)
            #expect(settings.showPreviews)
            #expect(settings.dockByDragging)
            #expect(settings.hoverControls)
            #expect(settings.dragOut == .likeFinder)
        }
        let displays = try JSONDecoder().decode(DisplaySettings.self, from: Data("{}".utf8))
        #expect(displays.brightnessKeys)
        #expect(displays.showInMenu)
    }

    @Test func choicesRoundTrip() throws {
        var settings = ShelfSettings()
        settings.followPointerScreen = false
        settings.notchDrop = false
        settings.dragOut = .alwaysCopy
        let back = try JSONDecoder().decode(ShelfSettings.self, from: JSONEncoder().encode(settings))
        #expect(!back.followPointerScreen)
        #expect(!back.notchDrop)
        #expect(back.dragOut == .alwaysCopy)
    }

    @Test func theNotchSwitchedOffIsNeverOffered() {
        var settings = ShelfSettings()
        settings.notchDrop = false
        #expect(!DragDecision.notchOffered(settings: settings, sourceIgnored: false, fnHeld: false))
        #expect(!DragDecision.notchOffered(settings: settings, sourceIgnored: false, fnHeld: true))
    }
}
