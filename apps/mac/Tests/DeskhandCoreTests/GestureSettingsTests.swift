import Foundation
import Testing
import DeskhandCore

@Suite struct GestureSettingsTests {
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    private func json(_ value: some Encodable) throws -> String {
        String(bytes: try encoder.encode(value), encoding: .utf8) ?? ""
    }

    @Test func gestureKeyCodesAsFingersDashDirection() throws {
        let gestures: [SwipeGesture: GestureAction] = [SwipeGesture(fingers: 3, direction: .left): .system]
        #expect(try json(gestures) == #"{"3-left":"system"}"#)
        let decoded = try JSONDecoder().decode(
            [SwipeGesture: GestureAction].self, from: Data(#"{"4-up":"system"}"#.utf8))
        #expect(decoded == [SwipeGesture(fingers: 4, direction: .up): .system])
        #expect(SwipeGesture.all.count == 8)
    }

    @Test func actionJSONShapes() throws {
        let id = UUID(uuidString: "5B1A0002-0000-4000-8000-000000000002")!
        let cases: [(GestureAction, String)] = [
            (.system, #""system""#),
            (.shell(command: "~/a.sh nav next"), #"{"shell":{"command":"~\/a.sh nav next"}}"#),
            (.shortcut(KeyCombo(keyCode: 49, modifiers: KeyCombo.control)),
             #"{"shortcut":{"keyCode":49,"modifiers":4096}}"#),
            (.switcher(shortcutID: id), #"{"switcher":{"shortcut":"5B1A0002-0000-4000-8000-000000000002"}}"#)
        ]
        for (action, expected) in cases {
            #expect(try json(action) == expected)
            #expect(try JSONDecoder().decode(GestureAction.self, from: Data(expected.utf8)) == action)
        }
    }

    @Test func unknownActionThrows() {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(GestureAction.self, from: Data(#""dance""#.utf8))
        }
    }

    @Test func profileWithoutGesturesDecodes() throws {
        let profile = try JSONDecoder().decode(
            MouseProfile.self, from: Data(#"{"name":"T","match":{"category":"trackpad"}}"#.utf8))
        #expect(profile.gestures.isEmpty)
        #expect(profile.swipeDistance == nil)
    }

    @Test func resolverMergesPerGesture() {
        let left = SwipeGesture(fingers: 3, direction: .left)
        let right = SwipeGesture(fingers: 3, direction: .right)
        var any = MouseProfile(name: "Any trackpad", match: DeviceMatch(category: .trackpad))
        any.gestures = [left: .shell(command: "A"), right: .shell(command: "B")]
        var device = MouseProfile(name: "Built-in", match: DeviceMatch(category: .trackpad, vendorID: 0x5AC))
        device.gestures = [left: .system]
        device.swipeDistance = 0.2
        let identity = DeviceIdentity(category: .trackpad, vendorID: 0x5AC, productID: 1, name: "Built-in")
        let resolved = ProfileResolver.resolve(for: identity, profiles: [any, device])
        #expect(resolved.gestures[left] == .system)
        #expect(resolved.gestures[right] == .shell(command: "B"))
        #expect(resolved.swipeDistance == 0.2)
        let inherited = ProfileResolver.inherited(before: device.id, in: [any, device]).settings
        #expect(inherited.gestures[left] == .shell(command: "A"))
    }

    @Test func swipeDistanceClampedAndDefaulted() {
        var profile = MouseProfile(name: "T", match: DeviceMatch(category: .trackpad))
        profile.swipeDistance = 0.9
        var settings = AppSettings()
        settings.mouse.profiles = [profile]
        #expect(settings.normalized().mouse.profiles[0].swipeDistance == 0.30)
        let identity = DeviceIdentity(category: .trackpad, vendorID: 1, productID: 1, name: "T")
        #expect(ProfileResolver.resolve(for: identity, profiles: []).swipeDistance == 0.10)
    }
}
