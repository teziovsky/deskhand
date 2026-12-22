/// DDC/CI packets for `IOAVServiceWriteI2C(service, 0x37, 0x51, …)` (MonitorControl's layout): the
/// 0x51 source byte is the I²C data address, so it is not in the packet but is in the checksum.
public enum DDCPacket {
    public static let brightness: UInt8 = 0x10
    /// 0x37 << 1, the display's write address, starts every checksum.
    private static let destination: UInt8 = 0x6E
    private static let source: UInt8 = 0x51

    public static func setVCP(_ code: UInt8, value: UInt16) -> [UInt8] {
        sealed([0x84, 0x03, code, UInt8(value >> 8), UInt8(value & 0xFF)])
    }

    /// A one-byte request is sealed with the bare address (MonitorControl's rule for single-byte sends).
    public static func getVCP(_ code: UInt8) -> [UInt8] {
        let body: [UInt8] = [0x82, 0x01, code]
        return body + [body.reduce(destination, ^)]
    }

    /// A "VCP feature reply": `6E 88 02 result code type maxHi maxLo curHi curLo checksum`. Some
    /// ASUS monitors answer `6E 80 BE …` with another checksum, so, like MonitorControl, the header and
    /// checksum are not required: the result byte, the feature code and sane values are.
    public static func parseReply(_ bytes: [UInt8], code: UInt8) -> (current: UInt16, max: UInt16)? {
        guard bytes.count >= 11, bytes[3] == 0x00, bytes[4] == code else { return nil }
        let max = UInt16(bytes[6]) << 8 | UInt16(bytes[7])
        let current = UInt16(bytes[8]) << 8 | UInt16(bytes[9])
        guard max > 0, current <= max else { return nil }
        return (current, max)
    }

    private static func sealed(_ body: [UInt8]) -> [UInt8] {
        body + [body.reduce(destination ^ source, ^)]
    }
}
