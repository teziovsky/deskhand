import Foundation
import Observation
import DeskhandCore

/// How DDC bytes reach a monitor; tests pass fakes, the app uses `DDCTransport.live(for:sameModelIndex:)`.
/// The calls block (I²C), so the channel runs them off the main thread, one at a time.
nonisolated struct DDCTransport: Sendable {
    var write: @Sendable ([UInt8]) -> Bool
    var read: @Sendable (Int) -> [UInt8]?
    var pause: @Sendable (Duration) async -> Void
    var now: @Sendable () -> TimeInterval

    static func waiting(_ duration: Duration) async {
        try? await Task.sleep(for: duration)
    }
}

/// Brightness over DDC/CI for one monitor. Writes are coalesced (only the latest value is sent, one at
/// a time), a failed write is retried twice, then the channel reports the failure and rests for 2 s.
@Observable final class DDCChannel {
    private(set) var lastError: String?
    @ObservationIgnored private let transport: DDCTransport
    /// One bus per monitor: reads and writes never interleave.
    @ObservationIgnored private let bus = DispatchQueue(label: "DDCChannel.bus", qos: .userInitiated)
    @ObservationIgnored private var pending: Double?
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var restUntil: TimeInterval = 0
    /// The monitor's brightness range from its reply (most report 100; PA278CGRV reports 400). Learned
    /// before the first write: guessing 100 would set a quarter of the range on such a monitor.
    @ObservationIgnored private var maxValue: UInt16?

    init(transport: DDCTransport) {
        self.transport = transport
    }

    /// Nil while writes are queued (the reply would be stale) or when the monitor does not answer.
    func readBrightness() async -> Double? {
        guard worker == nil, pending == nil else { return nil }
        guard let parsed = await readReply() else { return nil }
        maxValue = parsed.max
        return Double(parsed.current) / Double(parsed.max)
    }

    private func readReply() async -> (current: UInt16, max: UInt16)? {
        let transport = transport
        // Like MonitorControl: the request twice, then a longer wait before reading; a few tries.
        let reply = await onBus { () -> [UInt8]? in
            for _ in 0..<3 {
                guard transport.write(DDCPacket.getVCP(DDCPacket.brightness)) else { continue }
                Thread.sleep(forTimeInterval: 0.01)
                _ = transport.write(DDCPacket.getVCP(DDCPacket.brightness))
                Thread.sleep(forTimeInterval: 0.05)
                if let bytes = transport.read(11),
                   DDCPacket.parseReply(bytes, code: DDCPacket.brightness) != nil { return bytes }
                Thread.sleep(forTimeInterval: 0.02)
            }
            return nil
        }
        return reply.flatMap { DDCPacket.parseReply($0, code: DDCPacket.brightness) }
    }

    /// Fire and forget: the slider calls this on every move.
    func setBrightness(_ value: Double) {
        pending = min(max(value, 0), 1)
        guard worker == nil else { return }
        worker = Task { [weak self] in
            await self?.drain()
            self?.worker = nil
        }
    }

    /// Waits until queued writes are done (tests, quitting).
    func flush() async {
        await worker?.value
    }

    private func drain() async {
        while let value = pending {
            pending = nil
            guard transport.now() >= restUntil else { continue }
            if await send(value) {
                lastError = nil
            } else {
                lastError = String(localized: "The monitor did not take the brightness change.", bundle: .module)
                restUntil = transport.now() + 2
            }
            await transport.pause(.milliseconds(50))
        }
    }

    private func send(_ value: Double) async -> Bool {
        if maxValue == nil { maxValue = await readReply()?.max }
        let range = Double(maxValue ?? 100)
        let packet = DDCPacket.setVCP(DDCPacket.brightness, value: UInt16((value * range).rounded()))
        let transport = transport
        for attempt in 0..<3 {
            if attempt > 0 { await transport.pause(.milliseconds(40)) }
            // Twice, 10 ms apart, like MonitorControl: some monitors miss a single write.
            let sent = await onBus { () -> Bool in
                guard transport.write(packet) else { return false }
                Thread.sleep(forTimeInterval: 0.01)
                return transport.write(packet)
            }
            if sent { return true }
        }
        return false
    }

    private func onBus<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            bus.async { continuation.resume(returning: work()) }
        }
    }
}
