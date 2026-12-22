import Testing
@testable import DeskhandCore

@Suite struct DDCPacketTests {
    @Test func setBrightnessPacket() {
        #expect(DDCPacket.setVCP(0x10, value: 50) == [0x84, 0x03, 0x10, 0x00, 0x32, 0x9A])
    }

    @Test func getBrightnessPacket() {
        #expect(DDCPacket.getVCP(0x10) == [0x82, 0x01, 0x10, 0xFD])
    }

    @Test func parsesAReply() {
        let reply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x32, 0xF2]
        let parsed = DDCPacket.parseReply(reply, code: 0x10)
        #expect(parsed?.current == 50)
        #expect(parsed?.max == 100)
    }

    @Test func parseReplyRejectsImpossibleValues() {
        let reply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x00, 0x00, 0x32, 0xF3]  // max 0
        #expect(DDCPacket.parseReply(reply, code: 0x10) == nil)
        let over: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x01, 0x00, 0xF3]  // 256 of 100
        #expect(DDCPacket.parseReply(over, code: 0x10) == nil)
    }

    @Test func parseReplyRejectsAnotherCodeOrAnError() {
        let otherCode: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x12, 0x00, 0x00, 0x64, 0x00, 0x32, 0xF0]
        #expect(DDCPacket.parseReply(otherCode, code: 0x10) == nil)
        #expect(DDCPacket.parseReply([0x6E, 0x88], code: 0x10) == nil)
    }

    @Test func acceptsTheAsusReply() {
        // PA278CGV, 2026-11-29: non-standard header and checksum, values in the usual places.
        let reply: [UInt8] = [0x6E, 0x80, 0xBE, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x64, 0xA4]
        let parsed = DDCPacket.parseReply(reply, code: 0x10)
        #expect(parsed?.current == 100)
        #expect(parsed?.max == 100)
    }

    @Test func rejectsAStaleBuffer() {
        let stale: [UInt8] = [0x6E, 0x80, 0xBE, 0xD0, 0xA4, 0x0A, 0xF9, 0xAB, 0x2F, 0x9A, 0x2D]
        #expect(DDCPacket.parseReply(stale, code: 0x10) == nil)
    }
}
