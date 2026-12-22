import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

/// A fake I²C bus; the channel calls it from its own queue.
private final class FakeBus: @unchecked Sendable {
    private let lock = NSLock()
    private var storedWrites: [[UInt8]] = []
    private var storedFailures = 0
    private var storedNow: TimeInterval = 0
    var reply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x32, 0xF2]

    var writes: [[UInt8]] { lock.withLock { storedWrites } }
    /// Only the "set brightness" packets (reads of the maximum go out first).
    var sets: [[UInt8]] { writes.filter { $0.first == 0x84 } }
    var failures: Int {
        get { lock.withLock { storedFailures } }
        set { lock.withLock { storedFailures = newValue } }
    }
    var now: TimeInterval {
        get { lock.withLock { storedNow } }
        set { lock.withLock { storedNow = newValue } }
    }

    func write(_ bytes: [UInt8]) -> Bool {
        lock.withLock {
            storedWrites.append(bytes)
            guard storedFailures > 0 else { return true }
            storedFailures -= 1
            return false
        }
    }

    var transport: DDCTransport {
        DDCTransport(write: { self.write($0) }, read: { _ in self.reply }, pause: { _ in }, now: { self.now })
    }
}

@MainActor @Suite struct DDCChannelTests {
    private let bus = FakeBus()

    @Test func readsBrightnessAsAFraction() async {
        let channel = DDCChannel(transport: bus.transport)
        let value = await channel.readBrightness()
        #expect(value == 0.5)
        #expect(bus.writes == [DDCPacket.getVCP(0x10), DDCPacket.getVCP(0x10)])
    }

    @Test func writesAreCoalesced() async {
        let channel = DDCChannel(transport: bus.transport)
        channel.setBrightness(0.2)
        channel.setBrightness(0.3)
        channel.setBrightness(0.4)
        await channel.flush()
        // Values set before the writer runs collapse into the latest one.
        #expect(bus.sets == [DDCPacket.setVCP(0x10, value: 40), DDCPacket.setVCP(0x10, value: 40)])
        #expect(channel.lastError == nil)
    }

    @Test func noReadWhileWritesAreQueued() async {
        let channel = DDCChannel(transport: bus.transport)
        channel.setBrightness(0.2)
        let value = await channel.readBrightness()
        #expect(value == nil)
        await channel.flush()
    }

    @Test func failedWriteReportsAndBacksOff() async {
        let channel = DDCChannel(transport: bus.transport)
        _ = await channel.readBrightness()  // the maximum is known
        bus.failures = 3
        channel.setBrightness(0.5)
        await channel.flush()
        #expect(bus.sets.count == 3)  // three tries, each failing at its first write
        #expect(channel.lastError != nil)
        channel.setBrightness(0.6)
        await channel.flush()
        #expect(bus.sets.count == 3)  // still backing off
        bus.now = 2.5
        channel.setBrightness(0.7)
        await channel.flush()
        #expect(bus.sets.last == DDCPacket.setVCP(0x10, value: 70))
        #expect(channel.lastError == nil)
    }

    @Test func writesUseTheMonitorsOwnMaximum() async {
        // PA278CGRV, 2026-11-29: brightness runs 0…400.
        bus.reply = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x01, 0x90, 0x00, 0x64, 0x51]
        let channel = DDCChannel(transport: bus.transport)
        channel.setBrightness(1)
        await channel.flush()
        #expect(bus.sets.last == DDCPacket.setVCP(0x10, value: 400))
    }
}
