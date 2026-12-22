import Foundation
import Testing
import DeskhandCore
@testable import DeskhandApp

@MainActor
struct MouseNavigationTests {
    let liftID = UUID(uuidString: "5B1A0001-0000-4000-8000-000000000004")!
    let controller: MouseController

    init() {
        let store = SettingsStore(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("mouse-nav-\(UUID().uuidString)/settings.json"))
        store.load()
        controller = MouseController(
            store: store, box: MouseSettingsBox(store.settings.mouse), applier: PointerApplier(),
            targets: { [] }, isAvailable: true)
    }

    @Test func startsWithNothingToGoBackOrForwardTo() {
        #expect(!controller.canGoBack)
        #expect(!controller.canGoForward)
    }

    @Test func backPopsTheDevicePageAndForwardReopensIt() {
        controller.navigate(to: [liftID])
        #expect(controller.canGoBack)
        controller.goBack()
        #expect(controller.path.isEmpty)
        #expect(controller.canGoForward)
        controller.goForward()
        #expect(controller.path == [liftID])
        #expect(!controller.canGoForward)
    }

    @Test func popFromTheStackKeepsForward() {
        controller.navigate(to: [liftID])
        controller.navigate(to: [])
        #expect(controller.canGoForward)
    }

    @Test func openingAnotherPageClearsForward() {
        controller.navigate(to: [liftID])
        controller.goBack()
        controller.navigate(to: [controller.settings.profiles[0].id])
        #expect(!controller.canGoForward)
    }
}
