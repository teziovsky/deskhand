import Foundation
import DeskhandCore

/// The vertical-scrolling picker's states. A profile's own value decides it; `nil` fields inherit.
enum VerticalScrollMode: Hashable {
    case inherit
    /// No acceleration (0) plus a fixed distance per notch.
    case linear
    /// Explicit neutral override (acceleration 1, speed 0): the event passes through unscaled.
    case system
    /// Any other acceleration factor (e.g. the trackpad's ×1.5); shown, but not selectable.
    case scaled(Double)

    static let defaultLinearSpeed: Double = 15

    init(acceleration: Double?, speed: Double?) {
        switch acceleration {
        case nil: self = speed == nil ? .inherit : .linear
        case 0: self = .linear
        case 1 where speed == nil || speed == 0: self = .system
        case let factor?: self = .scaled(factor)
        }
    }
}

/// The modifier picker's states; `.inherit` removes the profile's own entry.
enum ModifierChoice: Hashable {
    case inherit, changeSpeed, scrollHorizontally, nothing

    init(_ action: ModifierAction?) {
        switch action {
        case nil: self = .inherit
        case .some(.changeSpeed): self = .changeSpeed
        case .some(.scrollHorizontally): self = .scrollHorizontally
        case .some(.none): self = .nothing
        }
    }
}

/// Edits the mouse profile editor makes, kept out of the view so tests drive the same code.
extension MouseProfile {
    var verticalScrollMode: VerticalScrollMode {
        VerticalScrollMode(acceleration: scroll.acceleration.vertical, speed: scroll.speed.vertical)
    }

    /// - Parameter inherited: what the profiles before this one provide (for the linear default distance).
    mutating func setVerticalScrollMode(_ mode: VerticalScrollMode, inherited: ScrollSettings) {
        switch mode {
        case .inherit:
            scroll.acceleration.vertical = nil
            scroll.speed.vertical = nil
        case .linear:
            let current = scroll.speed.vertical ?? inherited.speed.vertical
            scroll.acceleration.vertical = 0
            scroll.speed.vertical = current.flatMap { $0 > 0 ? $0 : nil } ?? VerticalScrollMode.defaultLinearSpeed
        case .system:
            scroll.acceleration.vertical = 1
            scroll.speed.vertical = 0
        case .scaled:
            break
        }
    }

    mutating func setModifier(_ choice: ModifierChoice, for key: ModifierKey, inherited: ScrollSettings) {
        switch choice {
        case .inherit:
            scroll.modifiers[key] = nil
        case .changeSpeed:
            if case .changeSpeed = scroll.modifiers[key] { return }
            if case .changeSpeed(let multiplier) = inherited.modifiers[key] {
                scroll.modifiers[key] = .changeSpeed(multiplier: multiplier)
            } else {
                scroll.modifiers[key] = .changeSpeed(multiplier: 2.0)
            }
        case .scrollHorizontally:
            scroll.modifiers[key] = .scrollHorizontally
        case .nothing:
            scroll.modifiers[key] = ModifierAction.none
        }
    }
}

/// What a profile inherits from the profiles listed before it, with the name of the profile each
/// inherited value comes from.
struct ProfileInheritance {
    let settings: ResolvedMouseSettings
    private let sources: [MouseProfile]

    init(for profile: MouseProfile, in profiles: [MouseProfile]) {
        (settings, sources) = ProfileResolver.inherited(before: profile.id, in: profiles)
    }

    var isEmpty: Bool { sources.isEmpty }

    /// The earlier profiles this one builds on, in list order.
    var sourceNames: [String] { sources.map(\.name) }

    /// "from <profile>" under a control whose value is inherited.
    static func caption(for source: String?) -> String? {
        source.map { String(localized: "from \($0)", bundle: .module) }
    }

    /// The last earlier profile that sets the field, i.e. the one the value is inherited from.
    func source<T>(_ field: (MouseProfile) -> T?) -> String? {
        sources.last { field($0) != nil }?.name
    }
}

/// The vertical acceleration segments: Linear and System, plus a read-only segment for any other factor
/// (e.g. the trackpad's ×1.5) so a tuned value is shown and only replaced when the user picks another.
enum VerticalModeSegments {
    static func options(for mode: VerticalScrollMode) -> [VerticalScrollMode] {
        if case .scaled = mode { return [.linear, .system, mode] }
        return [.linear, .system]
    }
}

/// The gesture picker's kinds of action (the action's details, e.g. the command, are edited next to it).
enum GestureChoice: Hashable {
    case system, shell, shortcut, switcher

    init(_ action: GestureAction) {
        switch action {
        case .system: self = .system
        case .shell: self = .shell
        case .shortcut: self = .shortcut
        case .switcher: self = .switcher
        }
    }
}

extension MouseProfile {
    /// The action that runs: the profile's own, else the inherited one, else macOS's.
    func effectiveGesture(_ gesture: SwipeGesture, inherited: ResolvedMouseSettings) -> GestureAction {
        gestures[gesture] ?? inherited.gestures[gesture] ?? .system
    }

    func gestureChoice(_ gesture: SwipeGesture, inherited: ResolvedMouseSettings) -> GestureChoice {
        GestureChoice(effectiveGesture(gesture, inherited: inherited))
    }

    /// Switches the kind of action, keeping what can be kept. macOS removes the profile's own entry, unless
    /// an earlier profile set an action that must be overridden.
    mutating func setGestureChoice(_ choice: GestureChoice, for gesture: SwipeGesture, inherited: ResolvedMouseSettings) {
        let current = effectiveGesture(gesture, inherited: inherited)
        guard GestureChoice(current) != choice else { return }
        switch choice {
        case .system:
            let inheritedAction = inherited.gestures[gesture] ?? .system
            gestures[gesture] = inheritedAction == .system ? nil : .system
        case .shell:
            gestures[gesture] = .shell(command: "")
        case .shortcut, .switcher:
            // Stored once the shortcut is recorded or the switcher shortcut is picked.
            break
        }
    }

    mutating func setGestureAction(_ action: GestureAction, for gesture: SwipeGesture) {
        gestures[gesture] = action
    }

    mutating func setSwipeDistance(_ value: Double) {
        swipeDistance = min(max(value, Self.swipeDistanceRange.lowerBound), Self.swipeDistanceRange.upperBound)
    }
}
