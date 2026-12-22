import Foundation
import Testing
import DeskhandCore

@Suite struct SwitcherSettingsTests {
    @Test func defaultsMatchSpec() {
        let settings = SwitcherSettings()
        #expect(settings.enabled)
        #expect(settings.shortcuts.map(\.name) == ["Visible desktops", "All desktops", "Active app"])
        let visible = settings.shortcuts[0], all = settings.shortcuts[1], app = settings.shortcuts[2]
        #expect(visible.combo == KeyCombo(keyCode: 48, modifiers: KeyCombo.command))
        #expect(visible.desktops == .visible && visible.view == .list && visible.apps == .all)
        #expect(all.combo == KeyCombo(keyCode: 48, modifiers: KeyCombo.command | KeyCombo.option))
        #expect(all.desktops == .all && all.view == .thumbnails && all.showDesktopNumber)
        #expect(app.combo == KeyCombo(keyCode: 50, modifiers: KeyCombo.command))
        #expect(app.apps == .activeApp && app.desktops == .visible && app.view == .list)
        #expect(settings.shortcuts.allSatisfy { $0.foldTabs })
        #expect(settings.appRules.map(\.bundleID) == ["com.apple.mail", "com.apple.finder"])
        #expect(settings.appRules.allSatisfy { $0.mode == .hideWhenNoWindows })
        #expect(settings.showWindowlessApps && settings.quickSwitch)
        #expect(settings.showOn == .pointerScreen)
        #expect(settings.aerospaceFocusCommand == nil)
        #expect(SwitcherSettings.defaultFocusCommand == "aerospace focus --window-id {id}")
    }

    @Test func missingSwitcherKeyGivesDefaults() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(settings.switcher == SwitcherSettings())
    }

    @Test func roundTrip() throws {
        var settings = SwitcherSettings()
        settings.quickSwitch = false
        settings.aerospaceFocusCommand = "~/bin/focus-window {id}"
        settings.shortcuts[1].order = .byDesktop
        settings.appRules.append(AppRule(bundleID: "me.proton.pass", name: "Proton Pass", mode: .alwaysHide))
        let decoded = try JSONDecoder().decode(SwitcherSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
    }

    @Test func partialShortcutDecodesWithDefaults() throws {
        let json = #"{"id":"5B1A0003-0000-4000-8000-0000000000AA","name":"X"}"#
        let shortcut = try JSONDecoder().decode(SwitcherShortcut.self, from: Data(json.utf8))
        #expect(shortcut.name == "X")
        #expect(shortcut.combo == nil)
        #expect(shortcut.desktops == .visible && shortcut.screens == .all && shortcut.apps == .all)
        #expect(shortcut.minimized == .atEnd && shortcut.hiddenApps == .atEnd)
        #expect(shortcut.view == .list && shortcut.order == .recent)
        #expect(!shortcut.showDesktopNumber && shortcut.foldTabs)
    }

    @Test func switcherModuleSwitch() {
        var settings = AppSettings()
        #expect(settings.isEnabled(.switcher))
        settings.setEnabled(.switcher, false)
        #expect(!settings.switcher.enabled)
        #expect(AppModule.allCases.suffix(2) == [.switcher, .layouts])
    }
}

@Suite struct SwitcherExceptionTests {
    @Test func exceptionAppsSwapTheCombo() throws {
        var shortcut = SwitcherShortcut.defaults[2]
        #expect(shortcut.suggestedExceptionCombo == KeyCombo(keyCode: 50, modifiers: KeyCombo.command | KeyCombo.option))
        shortcut.exceptionApps = [ExceptionApp(bundleID: "com.mitchellh.ghostty", name: "Ghostty")]
        shortcut.exceptionCombo = shortcut.suggestedExceptionCombo
        #expect(shortcut.effectiveCombo(frontmost: "com.apple.Safari") == shortcut.combo)
        #expect(shortcut.effectiveCombo(frontmost: nil) == shortcut.combo)
        #expect(shortcut.effectiveCombo(frontmost: "com.mitchellh.ghostty") == shortcut.exceptionCombo)
        shortcut.exceptionCombo = nil
        #expect(shortcut.effectiveCombo(frontmost: "com.mitchellh.ghostty") == nil)
        let decoded = try JSONDecoder().decode(SwitcherShortcut.self, from: JSONEncoder().encode(shortcut))
        #expect(decoded == shortcut)
    }

    @Test func oldShortcutsHaveNoExceptions() throws {
        let shortcut = try JSONDecoder().decode(SwitcherShortcut.self, from: Data(#"{"name":"x"}"#.utf8))
        #expect(shortcut.exceptionApps.isEmpty)
        #expect(shortcut.exceptionCombo == nil)
    }
}
