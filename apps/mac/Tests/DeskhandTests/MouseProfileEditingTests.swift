import Testing
import DeskhandCore
@testable import DeskhandApp

@MainActor
struct MouseProfileEditingTests {
    let trackpad = SampleMouse.settings.profiles.first { $0.name == "Built-in Trackpad" }!

    @Test func identityLineForLift() {
        let match = DeviceMatch(category: .mouse, vendorID: 0x046D, productID: 0xB031, serialNumber: "SERIAL01")
        #expect(MouseProfileEditor.identityLine(match, inheritsFrom: ["Any mouse"])
            == "Logitech · 046D:B031 · inherits from Any mouse")
    }

    @Test func identityLineForUnknownVendorWithoutInheritance() {
        let match = DeviceMatch(category: .mouse, vendorID: 0x1234, productID: 0x5678)
        #expect(MouseProfileEditor.identityLine(match, inheritsFrom: []) == "1234:5678")
    }

    @Test func identityLineForGenericProfile() {
        #expect(MouseProfileEditor.identityLine(DeviceMatch(category: .mouse), inheritsFrom: []) == "Any device")
    }

    @Test func captionNamesTheSource() {
        #expect(ProfileInheritance.caption(for: "Any mouse") == "from Any mouse")
        #expect(ProfileInheritance.caption(for: nil) == nil)
    }

    @Test func scaledModeIsShownNotWritten() {
        #expect(trackpad.verticalScrollMode == .scaled(1.5))
        #expect(VerticalModeSegments.options(for: .scaled(1.5)) == [.linear, .system, .scaled(1.5)])
        #expect(VerticalModeSegments.options(for: .linear) == [.linear, .system])
        var edited = trackpad
        edited.setVerticalScrollMode(.scaled(1.5), inherited: ScrollSettings())
        #expect(edited == trackpad)
    }

    @Test(arguments: [(true, false, true), (true, true, false), (false, false, false), (false, true, false)])
    func resetOnlyForOwnValues(hasOwnValue: Bool, inheritanceIsEmpty: Bool, expected: Bool) {
        #expect(MouseProfileEditor.showsReset(hasOwnValue: hasOwnValue, inheritanceIsEmpty: inheritanceIsEmpty)
            == expected)
    }
}

@MainActor
struct GestureEditingTests {
    let left = SwipeGesture(fingers: 3, direction: .left)
    var profile = MouseProfile(name: "Built-in", match: DeviceMatch(category: .trackpad, vendorID: 0x5AC))

    @Test func settingShellActionSavesProfile() {
        var edited = profile
        edited.setGestureChoice(.shell, for: left, inherited: ResolvedMouseSettings())
        #expect(edited.gestures[left] == .shell(command: ""))
        edited.setGestureAction(.shell(command: "~/a.sh nav next"), for: left)
        #expect(edited.gestures[left] == .shell(command: "~/a.sh nav next"))
        #expect(edited.gestureChoice(left, inherited: ResolvedMouseSettings()) == .shell)
        // Picking shell again keeps the command.
        edited.setGestureChoice(.shell, for: left, inherited: ResolvedMouseSettings())
        #expect(edited.gestures[left] == .shell(command: "~/a.sh nav next"))
    }

    @Test func choosingMacOSRemovesKeyUnlessInherited() {
        var edited = profile
        edited.gestures[left] = .shell(command: "x")
        edited.setGestureChoice(.system, for: left, inherited: ResolvedMouseSettings())
        #expect(edited.gestures[left] == nil)
        let inherited = ResolvedMouseSettings(gestures: [left: .shell(command: "from any")])
        edited.setGestureChoice(.system, for: left, inherited: inherited)
        #expect(edited.gestures[left] == .system)
        #expect(edited.effectiveGesture(left, inherited: inherited) == .system)
        #expect(profile.effectiveGesture(left, inherited: inherited) == .shell(command: "from any"))
    }

    @Test func swipeDistanceSliderClamps() {
        var edited = profile
        edited.setSwipeDistance(0.5)
        #expect(edited.swipeDistance == 0.30)
        edited.setSwipeDistance(0.01)
        #expect(edited.swipeDistance == 0.05)
    }
}
