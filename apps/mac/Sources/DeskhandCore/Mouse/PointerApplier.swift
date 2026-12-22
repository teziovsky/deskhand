// Adapted from LinearMouse (MIT), Copyright (c) 2021-2026 LinearMouse

/// A device whose pointer properties can be written and put back.
public protocol PointerTarget: AnyObject {
    /// Values read before the first write; `restore()` writes these back.
    var original: (acceleration: Double?, resolution: Double?, linearScaling: Int?) { get }
    func setLinearScaling(_ enabled: Bool) -> Bool
    func setResolution(_ resolution: Double) -> Bool
    func setAcceleration(_ acceleration: Double) -> Bool
    func restore() -> Bool
}

/// Applies resolved pointer settings, remembering what was last written to each target.
/// A target this applier never wrote to is never written by `restore`.
public final class PointerApplier {
    private enum State: Equatable {
        case applied(PointerSettings)
        /// A write failed part-way: the target is changed, its state unknown.
        case dirty
    }

    private var states: [ObjectIdentifier: State] = [:]

    public init() {}

    /// `disableAcceleration == true` turns on linear scaling and ignores speed (LinearMouse parity);
    /// otherwise a speed sets the resolution; with neither, the target is restored.
    /// Re-applying the last applied settings writes nothing. Returns false if a write failed
    /// (the next apply then writes everything again).
    public func apply(_ settings: PointerSettings, to target: PointerTarget) -> Bool {
        let key = ObjectIdentifier(target)
        let previous = states[key]
        guard previous != .applied(settings) else { return true }

        let succeeded: Bool
        if settings.disableAcceleration == true {
            succeeded = target.setLinearScaling(true)
        } else if let speed = settings.speed {
            succeeded = (!mayHaveLinearScaling(previous) || target.setLinearScaling(false))
                && target.setResolution(PointerMath.resolution(forSpeed: speed))
        } else {
            return restore(target)
        }
        states[key] = succeeded ? .applied(settings) : .dirty
        return succeeded
    }

    /// Writes the target's original values back if this applier changed it.
    public func restore(_ target: PointerTarget) -> Bool {
        guard states.removeValue(forKey: ObjectIdentifier(target)) != nil else { return true }
        return target.restore()
    }

    /// Drops state for a target that went away (nothing is written).
    public func forget(_ target: PointerTarget) {
        states.removeValue(forKey: ObjectIdentifier(target))
    }

    private func mayHaveLinearScaling(_ state: State?) -> Bool {
        switch state {
        case nil: false
        case .dirty: true
        case .applied(let settings): settings.disableAcceleration == true
        }
    }
}
