import CoreGraphics
import Foundation
import Testing
import DeskhandCore
@testable import DeskhandApp

@MainActor @Suite final class LayoutsModuleTests {
    var settings = LayoutSettings()
    var registered: [KeyCombo] = []
    var refused: Set<KeyCombo> = []
    var reports: [(String, String?)] = []
    let display = CurrentDisplays([
        .init(key: DisplayKey(vendor: 1, model: 1, serial: 0), name: "Built-in", isBuiltIn: true,
              frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
              visible: CGRect(x: 0, y: 0, width: 1512, height: 945), screenNumber: 1)
    ])

    func module() -> LayoutsModule {
        let executor = LayoutExecutor(deps: .init(
            apps: { [] }, windows: { _ in [] }, aerospace: { nil }, move: { _, _ in }, setFrame: { _, _, _ in true },
            launch: { _ in false }, pause: { _ in }, minimize: { _, _ in }, hide: { _ in }))
        return LayoutsModule(deps: .init(
            settings: { [unowned self] in settings },
            displays: { [unowned self] in display },
            register: { [unowned self] combo, _ in
                guard !refused.contains(combo) else { return nil }
                registered.append(combo)
                return NSObject()
            },
            report: { [unowned self] in reports.append(($0, $1)) }), executor: executor)
    }

    static let zero = KeyCombo(keyCode: 29, modifiers: KeyCombo.command | KeyCombo.option | KeyCombo.control)
    static let nine = KeyCombo(keyCode: 25, modifiers: KeyCombo.command | KeyCombo.option | KeyCombo.control)

    @Test func registersOneHotKeyPerLayout() {
        settings.layouts = [
            WindowLayout(name: "Work", combo: Self.zero), WindowLayout(name: "Talk", combo: Self.nine),
            WindowLayout(name: "No key")
        ]
        let module = module()
        module.start()
        #expect(registered == [Self.zero, Self.nine])
        #expect(module.registeredCount == 2)
        #expect(module.menuLayouts.count == 3)
        refused = [Self.nine]
        #expect(!module.applySettings(settings))
        #expect(module.failed == [settings.layouts[1].id])
    }

    @Test func offRegistersNothing() {
        settings.layouts = [WindowLayout(name: "Work", combo: Self.zero)]
        let module = module()
        module.applySettings(settings)
        #expect(registered.isEmpty)
        module.start()
        module.stop()
        #expect(module.registeredCount == 0)
        #expect(module.menuLayouts.isEmpty)
        settings.enabled = false
        module.start()
        #expect(module.registeredCount == 0)
    }

    @Test func arrangeReportsNoVariant() async {
        let other = LayoutDisplay(
            key: DisplayKey(vendor: 5, model: 5, serial: 5), name: "Dell", isBuiltIn: false, width: 1, height: 1)
        let layout = WindowLayout(name: "Work", variants: [LayoutVariant(displays: [other])])
        settings.layouts = [layout]
        let report = await module().arrangeNow(layout.id)
        #expect(report == nil)
        #expect(reports.first?.0.contains("Work") == true)
    }

    @Test func arrangeReportsResult() async {
        let layout = WindowLayout(name: "Work", variants: [LayoutVariant(displays: display.displays, placements: [
            Placement(bundleID: "x", appName: "X", display: 0, zone: .full)
        ])])
        settings.layouts = [layout]
        let report = await module().arrangeNow(layout.id)
        #expect(report?.missing == ["X"])
        #expect(reports.first?.1?.contains("X") == true)
    }
}
