import Foundation
import Testing
@testable import DeskhandCore

/// A settings file that is partly invalid, unreadable or written in bursts.
@Suite final class SettingsResilienceTests {
    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tmb-tests-\(UUID().uuidString)")
    private var fileURL: URL { dir.appendingPathComponent("settings.json") }

    init() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: dir)
    }

    private func write(_ json: String) throws {
        try Data(json.utf8).write(to: fileURL)
    }

    private func siblings(_ tag: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains(".\(tag)-") }
    }

    // MARK: Invalid values

    @Test func anUnknownEnumValueFallsBackAndTheRestIsKept() throws {
        try write(#"{"shelf": {"mode": "hovering", "edge": "left", "notchDrop": false}}"#)
        let store = SettingsStore(fileURL: fileURL)
        guard case .repaired(let backup?, let invalid) = store.load() else {
            Issue.record("expected .repaired")
            return
        }
        #expect(invalid == ["shelf.mode"])
        #expect(store.settings.shelf.mode == .floating)
        #expect(store.settings.shelf.edge == .left)
        #expect(!store.settings.shelf.notchDrop)
        // The file as it was is kept, and the repaired one is on disk: the next launch is clean.
        #expect(try String(contentsOf: backup, encoding: .utf8).contains("hovering"))
        #expect(try siblings("broken").isEmpty)
        let again = SettingsStore(fileURL: fileURL)
        #expect(again.load() == .loaded)
        #expect(again.settings == store.settings)
        #expect(try siblings("original").count == 1)
    }

    @Test func aSectionWithMissingKeysIsNotInvalid() throws {
        try write(#"{"displays": {"blueLight": {"enabled": true}}}"#)
        let store = SettingsStore(fileURL: fileURL)
        #expect(store.load() == .loaded)
        #expect(store.settings.displays.blueLight == .init(enabled: true, strength: 0.65, off: []))
    }

    @Test func aWrongTypeFallsBackToTheDefault() throws {
        try write(#"{"displays": {"revertDelay": "soon", "showOverlay": false}}"#)
        let store = SettingsStore(fileURL: fileURL)
        guard case .repaired(_, let invalid) = store.load() else {
            Issue.record("expected .repaired")
            return
        }
        #expect(invalid == ["displays.revertDelay"])
        #expect(store.settings.displays.revertDelay == 15)
        #expect(!store.settings.displays.showOverlay)
    }

    @Test func onlyTheInvalidElementOfAListIsDropped() throws {
        try write("""
            {"mouse": {"profiles": [
                {"name": "Good", "match": {"category": "mouse"}},
                {"name": "Bad", "match": {"category": "joystick"}},
                {"name": "Pad", "match": {"category": "trackpad"}}
            ]}}
            """)
        let store = SettingsStore(fileURL: fileURL)
        guard case .repaired(_, let invalid) = store.load() else {
            Issue.record("expected .repaired")
            return
        }
        #expect(invalid == ["mouse.profiles[1]"])
        #expect(store.settings.mouse.profiles.map(\.name) == ["Good", "Pad"])
    }

    @Test func onlyTheInvalidEntryOfADictionaryIsDropped() throws {
        try write("""
            {"mouse": {"profiles": [{"name": "Pad", "match": {"category": "trackpad"}, "gestures": {
                "3-left": {"shell": {"command": "true"}}, "5-left": "system", "4-up": "dance"
            }}]}}
            """)
        let store = SettingsStore(fileURL: fileURL)
        guard case .repaired(_, let invalid) = store.load() else {
            Issue.record("expected .repaired")
            return
        }
        #expect(Set(invalid) == ["mouse.profiles[0].gestures.5-left", "mouse.profiles[0].gestures.4-up"])
        #expect(store.settings.mouse.profiles[0].gestures
            == [SwipeGesture(fingers: 3, direction: .left): .shell(command: "true")])
    }

    @Test func aLayoutVariantWithABadDisplayGoesAsAWhole() throws {
        try write("""
            {"layouts": {"layouts": [{"name": "Work", "variants": [
                {"displays": [{"name": "no key"}], "placements": []},
                {"displays": [], "placements": [{"bundleID": "com.apple.mail"}, {"appName": "no bundle id"}]}
            ]}]}}
            """)
        let store = SettingsStore(fileURL: fileURL)
        guard case .repaired = store.load() else {
            Issue.record("expected .repaired")
            return
        }
        let variants = try #require(store.settings.layouts.layouts.first).variants
        #expect(variants.count == 1)
        #expect(variants[0].placements.map(\.bundleID) == ["com.apple.mail"])
    }

    @Test func aFileThatIsNotAnObjectIsStillCorrupt() throws {
        try write("[1, 2, 3]")
        let store = SettingsStore(fileURL: fileURL)
        guard case .corrupt = store.load() else {
            Issue.record("expected .corrupt")
            return
        }
        #expect(try siblings("broken").count == 1)
    }

    // MARK: Values out of range

    @Test func hugeValuesAreClampedOnLoad() throws {
        try write("""
            {"mouse": {"profiles": [{"name": "M", "match": {"category": "mouse"},
                "scroll": {"acceleration": {"vertical": 1e19, "horizontal": -3}}}]},
             "displays": {"blueLight": {"strength": 7}},
             "layouts": {"layouts": [{"name": "W", "variants": [{"displays": [], "placements": [
                {"bundleID": "a", "zone": {"frame": {"x": -2, "y": 0.5, "width": 1e300, "height": 0.25}}}]}]}]}}
            """)
        let store = SettingsStore(fileURL: fileURL)
        #expect(store.load() == .loaded)
        let scroll = store.settings.mouse.profiles[0].scroll
        #expect(scroll.acceleration == Axes(vertical: 100, horizontal: 0))
        #expect(store.settings.displays.blueLight.strength == 1)
        #expect(store.settings.layouts.layouts[0].variants[0].placements[0].zone
            == .frame(x: 0, y: 0.5, width: 1, height: 0.25))
    }

    /// The tap runs this for every scroll event: no factor may trap it.
    @Test(arguments: [1e19, -1e19, .infinity, -.infinity, .nan])
    func scrollingNeverTrapsOnAnExtremeFactor(_ factor: Double) {
        let delta = ScrollDelta(
            lineY: 3, lineX: 1, pointY: 30, pointX: 10, fixedY: 3, fixedX: 1, isContinuous: false,
            hasMomentum: false)
        let settings = ScrollSettings(
            acceleration: Axes(vertical: factor, horizontal: factor), speed: Axes(vertical: 15))
        _ = ScrollTransform.transform(delta, settings: settings, modifiers: [])
        _ = ScrollTransform.transform(delta, settings: settings, modifiers: [.option])
    }

    // MARK: Missing and unreadable files

    /// A folder where the file should be: it exists, but cannot be read as data.
    private func makeUnreadable() throws {
        try? FileManager.default.removeItem(at: fileURL)
        try FileManager.default.createDirectory(at: fileURL, withIntermediateDirectories: true)
    }

    @Test func anUnreadableFileAtLaunchGivesDefaultsThatAreNeverSaved() throws {
        try makeUnreadable()
        let store = SettingsStore(fileURL: fileURL)
        #expect(store.load() == .unreadable)
        #expect(store.settings == .defaults)
        #expect(store.savingBlocked)
        var changed = store.settings
        changed.shelf.enabled = false
        #expect(throws: SettingsStoreError.fileUnreadable) { try store.save(changed) }
        #expect(store.settings == .defaults)
    }

    @Test func reloadKeepsTheSettingsWhenTheFileIsUnreadableOrMissing() throws {
        let store = SettingsStore(fileURL: fileURL)
        var current = AppSettings.defaults
        current.shelf.enabled = false
        try store.save(current)

        try FileManager.default.removeItem(at: fileURL)
        #expect(store.load(onCorrupt: .keepCurrent) == .missingFile)
        #expect(store.settings == current)

        try makeUnreadable()
        #expect(store.load(onCorrupt: .keepCurrent) == .unreadable)
        #expect(store.settings == current)
        #expect(!store.savingBlocked)
    }

    @Test func aReadableFileLiftsTheBlock() throws {
        try makeUnreadable()
        let store = SettingsStore(fileURL: fileURL)
        store.load()
        try FileManager.default.removeItem(at: fileURL)
        try write(#"{"shelf": {"enabled": false}}"#)
        #expect(store.load(onCorrupt: .keepCurrent) == .loaded)
        #expect(!store.savingBlocked)
        try store.save(store.settings)
    }

    // MARK: Bursts of saves

    private final class Clock {
        var time: TimeInterval = 100
        var requested: [TimeInterval] = []
    }

    private func throttled() -> (SettingsStore, Clock) {
        let clock = Clock()
        let store = SettingsStore(fileURL: fileURL)
        store.throttle = WriteThrottle(
            interval: 1, now: { clock.time }, requestFlush: { clock.requested.append($0) })
        return (store, clock)
    }

    private func strengthOnDisk() throws -> Double {
        let reader = SettingsStore(fileURL: fileURL)
        reader.load()
        return reader.settings.displays.blueLight.strength
    }

    private func settings(strength: Double) -> AppSettings {
        var settings = AppSettings.defaults
        settings.displays.blueLight.strength = strength
        return settings
    }

    @Test func aBurstIsWrittenOnceAtItsStartAndOnceAtItsEnd() throws {
        let (store, clock) = throttled()
        try store.save(settings(strength: 0.1))
        #expect(try strengthOnDisk() == 0.1)

        clock.time += 0.25
        try store.save(settings(strength: 0.2))
        clock.time += 0.25
        try store.save(settings(strength: 0.3))
        // In memory at once (the filter follows the slider); on disk still the first value.
        #expect(store.settings.displays.blueLight.strength == 0.3)
        #expect(try strengthOnDisk() == 0.1)
        #expect(clock.requested == [0.75])

        clock.time += 0.5
        store.flushDeferredWrite()
        #expect(try strengthOnDisk() == 0.3)
    }

    @Test func aSaveAfterAQuietSecondIsWrittenAtOnce() throws {
        let (store, clock) = throttled()
        try store.save(settings(strength: 0.1))
        clock.time += 1.5
        try store.save(settings(strength: 0.4))
        #expect(try strengthOnDisk() == 0.4)
        #expect(clock.requested.isEmpty)
    }

    @Test func flushWritesWhatABurstLeftInMemory() throws {
        let (store, clock) = throttled()
        try store.save(settings(strength: 0.1))
        clock.time += 0.1
        try store.save(settings(strength: 0.5))
        try store.flush()
        #expect(try strengthOnDisk() == 0.5)
    }

    @Test func movingToAnotherFileWritesTheOldOneFirstAndTheNewOneAtOnce() throws {
        let (store, clock) = throttled()
        try store.save(settings(strength: 0.1))
        clock.time += 0.1
        try store.save(settings(strength: 0.5))
        let other = dir.appendingPathComponent("other.json")
        store.relocate(to: other)
        #expect(try strengthOnDisk() == 0.5)
        try store.save(settings(strength: 0.6))
        let reader = SettingsStore(fileURL: other)
        reader.load()
        #expect(reader.settings.displays.blueLight.strength == 0.6)
    }

    @Test func aDeferredWriteThatFailsIsReported() throws {
        let (store, clock) = throttled()
        try store.save(settings(strength: 0.1))
        clock.time += 0.1
        try store.save(settings(strength: 0.5))
        try makeUnreadable()
        var reported = false
        store.onDeferredWriteError = { _ in reported = true }
        store.flushDeferredWrite()
        #expect(reported)
    }
}
