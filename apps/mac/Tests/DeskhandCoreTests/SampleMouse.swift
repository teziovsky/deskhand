import Foundation
import DeskhandCore

/// A set-up mouse module: a base profile, two devices that inherit from it or not, and a trackpad.
enum SampleMouse {
    static let settings = MouseSettings(profiles: [
        MouseProfile(
            id: UUID(uuidString: "5B1A0001-0000-4000-8000-000000000001")!,
            name: "Any mouse",
            match: DeviceMatch(category: .mouse),
            pointer: PointerSettings(disableAcceleration: true),
            scroll: ScrollSettings(
                reverseVertical: true,
                acceleration: Axes(vertical: 0),
                speed: Axes(vertical: 15),
                modifiers: [.option: .changeSpeed(multiplier: 2.5)])),
        MouseProfile(
            id: UUID(uuidString: "5B1A0001-0000-4000-8000-000000000002")!,
            name: "USB Receiver",
            match: DeviceMatch(category: .mouse, vendorID: 0x046D, productID: 0xC548),
            pointer: PointerSettings(disableAcceleration: true, speed: 0.45),
            scroll: ScrollSettings(
                reverseVertical: true,
                acceleration: Axes(vertical: 0),
                speed: Axes(vertical: 15),
                modifiers: [.option: .changeSpeed(multiplier: 2.5)])),
        MouseProfile(
            id: UUID(uuidString: "5B1A0001-0000-4000-8000-000000000003")!,
            name: "Built-in Trackpad",
            match: DeviceMatch(category: .trackpad, vendorID: 0, productID: 0),
            scroll: ScrollSettings(acceleration: Axes(vertical: 1.5, horizontal: 1))),
        MouseProfile(
            id: UUID(uuidString: "5B1A0001-0000-4000-8000-000000000004")!,
            name: "LIFT",
            match: DeviceMatch(category: .mouse, vendorID: 0x046D, productID: 0xB031, serialNumber: "SERIAL01"),
            pointer: PointerSettings(disableAcceleration: true),
            scroll: ScrollSettings(
                reverseVertical: true,
                acceleration: Axes(vertical: 0),
                speed: Axes(vertical: 15)))
    ])
}
