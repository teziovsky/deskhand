import AppKit
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite final class ShelfPresenterTests {
    private var calls: [String] = []
    private var pending: [@MainActor () -> Void] = []
    private let screen = CGRect(x: 0, y: 0, width: 1800, height: 1140)
    private let model: ShelfModel = {
        let store = ShelfStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("ShelfPresenterTests-\(UUID().uuidString)"))
        return ShelfModel(store: store, importer: DropImporter(itemsDirectory: store.itemsDirectory))
    }()

    private func makePresenter(_ settings: ShelfSettings = ShelfSettings()) -> ShelfPresenter {
        ShelfPresenter(
            model: model, settings: settings,
            driver: .init(
                present: { [unowned self] in calls.append("present \($0)") },
                dismiss: { [unowned self] in calls.append("dismiss \($0)") }),
            screen: { [unowned self] _ in screen },
            after: { [unowned self] _, work in pending.append(work) })
    }

    private func drag(from source: String? = "com.apple.finder", at pointer: CGPoint = CGPoint(x: 900, y: 500),
                      fn: Bool = false) -> DragInfo {
        DragInfo(pointer: pointer, sourceBundleID: source, fn: fn)
    }

    private func runPending() {
        let work = pending
        pending = []
        work.forEach { $0() }
    }

    @Test func dragShowsAndHidesWhenNothingDropped() {
        let presenter = makePresenter()
        presenter.dragStarted(drag())
        #expect(presenter.isShown)
        #expect(presenter.shownForDrag)
        presenter.dragEnded()
        #expect(presenter.isShown)  // waits a moment for a drop to land
        runPending()
        #expect(!presenter.isShown)
    }

    @Test func dragThatDroppedKeepsTheShelf() {
        let presenter = makePresenter()
        presenter.dragStarted(drag())
        model.add(urls: [URL(fileURLWithPath: "/etc/hosts")])
        presenter.itemsAdded()
        presenter.dragEnded()
        runPending()
        #expect(presenter.isShown)
        #expect(!presenter.shownForDrag)
    }

    @Test func userShownShelfIsNotHiddenByADragEnd() {
        let presenter = makePresenter()
        presenter.show(reason: .user)
        presenter.dragStarted(drag())
        presenter.dragEnded()
        runPending()
        #expect(presenter.isShown)
    }

    @Test func ignoredAppDoesNotShow() {
        let ignored = IgnoredApp(bundleID: "com.example.ignored", name: "Ignored")
        let presenter = makePresenter(ShelfSettings(ignoredApps: [ignored]))
        presenter.dragStarted(drag(from: "com.example.ignored"))
        #expect(!presenter.isShown)
    }

    @Test func edgeShelfStaysWhileItHasItems() {
        let presenter = makePresenter(ShelfSettings(mode: .edge))
        presenter.dragStarted(drag())
        model.add(urls: [URL(fileURLWithPath: "/etc/hosts")])
        presenter.itemsAdded()
        presenter.dragEnded()
        runPending()
        #expect(presenter.isShown)
        #expect(calls.first == "present edge(right)")
    }

    @Test func emptyEdgeShelfHidesAfterADragWithoutDrop() {
        let presenter = makePresenter(ShelfSettings(mode: .edge))
        presenter.contentsChanged()
        presenter.dragStarted(drag())
        presenter.dragMoved(to: CGPoint(x: 1000, y: 500), fn: false)
        presenter.dragEnded()
        runPending()
        #expect(!presenter.isShown)
    }

    @Test func edgeShelfHidesWhenEmptied() {
        let presenter = makePresenter(ShelfSettings(mode: .edge))
        model.add(urls: [URL(fileURLWithPath: "/etc/hosts")])
        presenter.itemsAdded()
        #expect(presenter.isShown)
        model.clear()
        presenter.contentsChanged()
        #expect(!presenter.isShown)
    }

    @Test func edgeShelfWithItemsShowsAtLaunch() {
        model.add(urls: [URL(fileURLWithPath: "/etc/hosts")])
        let presenter = makePresenter(ShelfSettings(mode: .edge))
        presenter.contentsChanged()
        #expect(presenter.isShown)
    }

    @Test func nearEdgeShowsOnlyAtTheEdge() {
        let presenter = makePresenter(ShelfSettings(mode: .edge, appearWhileDragging: .nearEdge))
        presenter.dragStarted(drag())
        #expect(!presenter.isShown)
        presenter.dragMoved(to: CGPoint(x: 1799, y: 500), fn: false)
        #expect(presenter.isShown)
        presenter.dragMoved(to: CGPoint(x: 1700, y: 500), fn: false)
        #expect(presenter.isShown)  // it stays while the pointer goes to it
    }

    @Test func fnFlipsMidDrag() {
        let presenter = makePresenter()
        presenter.dragStarted(drag())
        #expect(presenter.isShown)
        presenter.dragMoved(to: CGPoint(x: 910, y: 500), fn: true)
        #expect(!presenter.isShown)
        presenter.dragMoved(to: CGPoint(x: 920, y: 500), fn: false)
        #expect(presenter.isShown)
    }

    @Test func atPointerAnchorsAtThePointer() {
        let presenter = makePresenter(ShelfSettings(appearWhileDragging: .atPointer))
        presenter.dragStarted(drag(at: CGPoint(x: 300, y: 400)))
        #expect(calls.first == "present floating(springPop, at: (300.0, 400.0))")
    }

    @Test func userShowDoesNotJumpToThePointer() {
        let presenter = makePresenter(ShelfSettings(appearWhileDragging: .atPointer))
        presenter.show(reason: .user)
        #expect(calls.first == "present floating(springPop, at: nil)")
    }

    @Test func modeSwitchReplacesTheStyle() {
        let presenter = makePresenter()
        presenter.show(reason: .user)
        presenter.settingsChanged(ShelfSettings(mode: .edge, edge: .left))
        // The new style comes only after the old one has gone.
        #expect(calls == ["present floating(springPop, at: nil)", "dismiss floating(springPop, at: nil)"])
        runPending()
        #expect(calls.last == "present edge(left)")
        #expect(presenter.isShown)
    }

    @Test func presentingTwiceReentrantlyIsPrevented() {
        var presenter: ShelfPresenter?
        var presents = 0
        model.add(urls: [URL(fileURLWithPath: "/etc/hosts")])
        presenter = ShelfPresenter(
            model: model, settings: ShelfSettings(mode: .edge),
            driver: .init(
                present: { _ in
                    presents += 1
                    presenter?.contentsChanged()  // a save during present (refreshMissing)
                },
                dismiss: { _ in }),
            screen: { [unowned self] _ in screen },
            after: { [unowned self] _, work in pending.append(work) })
        presenter?.contentsChanged()
        #expect(presents == 1)
    }

    @Test func acceptedDropKeepsTheShelf() {
        let presenter = makePresenter()
        presenter.dragStarted(drag())
        presenter.dropAccepted()
        presenter.dragEnded()
        runPending()
        #expect(presenter.isShown)
        #expect(!presenter.shownForDrag)
    }

    @Test func dropCountedLateStillKeepsTheShelf() {
        let presenter = makePresenter()
        presenter.dragStarted(drag())
        presenter.dragEnded()
        model.add(urls: [URL(fileURLWithPath: "/etc/hosts")])  // e.g. promised files arriving
        runPending()
        #expect(presenter.isShown)
        #expect(!presenter.shownForDrag)
    }

    @Test func pendingHideFromTheLastDragDoesNotHitTheNextOne() {
        let presenter = makePresenter()
        presenter.dragStarted(drag())
        presenter.dragEnded()
        presenter.dragStarted(drag())
        runPending()
        #expect(presenter.isShown)
    }

    @Test func previewReplaysTheFloatingAnimation() {
        let presenter = makePresenter(ShelfSettings(floatingAnimation: .fadeRise))
        presenter.preview()
        #expect(calls == ["present floating(fadeRise, at: nil)"])
        presenter.preview()
        runPending()
        #expect(calls.suffix(2) == ["dismiss floating(fadeRise, at: nil)", "present floating(fadeRise, at: nil)"])
        #expect(presenter.isShown)
    }

    @Test func toggleHidesAUserShownShelf() {
        let presenter = makePresenter()
        presenter.toggle()
        presenter.toggle()
        #expect(!presenter.isShown)
        #expect(calls.count == 2)
    }

    // Visible while it holds files; empty, it goes once the pointer leaves it.

    @Test func emptyShelfHidesWhenThePointerLeaves() {
        let presenter = makePresenter()
        presenter.show(reason: .user)
        presenter.pointerEntered()
        #expect(presenter.isShown)
        presenter.pointerLeft()
        #expect(!presenter.isShown)
    }

    @Test func shelfWithFilesStaysWhenThePointerLeaves() {
        let presenter = makePresenter()
        model.add(urls: [URL(fileURLWithPath: "/etc/hosts")])
        presenter.itemsAdded()
        presenter.pointerEntered()
        presenter.pointerLeft()
        #expect(presenter.isShown)
    }

    @Test func floatingShelfWithFilesShowsAtLaunch() {
        model.add(urls: [URL(fileURLWithPath: "/etc/hosts")])
        let presenter = makePresenter()
        presenter.contentsChanged()
        #expect(presenter.isShown)
    }

    @Test func lastFileOutWaitsForThePointerToLeave() {
        let presenter = makePresenter()
        model.add(urls: [URL(fileURLWithPath: "/etc/hosts")])
        presenter.itemsAdded()
        presenter.pointerEntered()
        model.clear()
        presenter.contentsChanged()
        #expect(presenter.isShown)
        presenter.pointerLeft()
        #expect(!presenter.isShown)
    }

    @Test func emptiedWithThePointerAwayHidesAtOnce() {
        let presenter = makePresenter()
        model.add(urls: [URL(fileURLWithPath: "/etc/hosts")])
        presenter.itemsAdded()
        model.clear()
        presenter.contentsChanged()
        #expect(!presenter.isShown)
    }

    @Test func aShelfHiddenByHandStaysHiddenUntilSomethingIsAdded() {
        let presenter = makePresenter()
        model.add(urls: [URL(fileURLWithPath: "/etc/hosts")])
        presenter.itemsAdded()
        presenter.toggle()
        presenter.contentsChanged()
        #expect(!presenter.isShown)
        model.add(urls: [URL(fileURLWithPath: "/etc/shells")])
        presenter.itemsAdded()
        #expect(presenter.isShown)
    }

    @Test func emptyShelfAfterADragWaitsWhileThePointerIsOnIt() {
        let presenter = makePresenter()
        presenter.dragStarted(drag())
        presenter.pointerEntered()
        presenter.dragEnded()
        runPending()
        #expect(presenter.isShown)
        presenter.pointerLeft()
        #expect(!presenter.isShown)
    }

    @Test func theNotchIsNotOfferedForAnIgnoredApp() {
        let ignored = [IgnoredApp(bundleID: "com.example.ignored", name: "X")]
        let presenter = makePresenter(ShelfSettings(ignoredApps: ignored))
        presenter.dragStarted(drag(from: "com.example.ignored"))
        #expect(!presenter.notchOffered(fn: false))
        #expect(presenter.notchOffered(fn: true))
        presenter.dragEnded()
        presenter.dragStarted(drag(from: "com.apple.finder"))
        #expect(presenter.notchOffered(fn: false))
    }

    /// The notch lights up when the shelf would come for the drag.
    @Test func theNotchLightsUpAsTheShelfWouldCome() {
        let presenter = makePresenter()
        #expect(!presenter.wantsShelf(at: CGPoint(x: 900, y: 500), fn: false))
        presenter.dragStarted(drag())
        #expect(presenter.wantsShelf(at: CGPoint(x: 900, y: 500), fn: false))
        #expect(!presenter.wantsShelf(at: CGPoint(x: 900, y: 500), fn: true))
        presenter.dragEnded()
        let never = makePresenter(ShelfSettings(appearWhileDragging: .never))
        never.dragStarted(drag())
        #expect(!never.wantsShelf(at: CGPoint(x: 900, y: 500), fn: false))
    }

    @Test func anEmptyShelfCanStayWhenThePointerLeaves() {
        var settings = ShelfSettings()
        settings.hideEmptyOnPointerLeave = false
        let presenter = makePresenter(settings)
        presenter.show(reason: .user)
        presenter.pointerEntered()
        presenter.pointerLeft()
        #expect(presenter.isShown)
    }
}
