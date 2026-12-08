// Models the 20-byte 5B...FF checksummed frame family, not the N112 (service 5500) family.
// Framing and checksum follow the Jupiter report and are placeholder guesses until they are checked
// against the RTR in milestone 3. Every row of the Bike protocol table in docs/project-plan.md is still
// "To check".
public struct Packet: Hashable, Sendable {
    public static let length = 20
    public static let payloadLength = 16
    public static let startByte: UInt8 = 0x5B
    public static let endByte: UInt8 = 0xFF
    public static let payloadRange = 2...17

    public let dataID: UInt8
    public let payload: [UInt8]

    // Pads a short payload with zeros; nil when it is longer than 16 bytes.
    public init?(dataID: UInt8, payload: [UInt8] = []) {
        guard payload.count <= Self.payloadLength else { return nil }
        self.dataID = dataID
        self.payload = payload + Array(repeating: 0, count: Self.payloadLength - payload.count)
    }

    // Builds a packet from values keyed by their absolute byte position (2 to 17); other bytes are zero.
    public init(dataID: UInt8, fields: KeyValuePairs<Int, UInt8>) {
        var payload = [UInt8](repeating: 0, count: Self.payloadLength)
        for (index, value) in fields {
            precondition(Self.payloadRange.contains(index), "Payload bytes run from 2 to 17")
            payload[index - Self.payloadRange.lowerBound] = value
        }
        self.dataID = dataID
        self.payload = payload
    }

    public init(bytes: [UInt8]) throws(PacketError) {
        guard bytes.count == Self.length else { throw .wrongLength(bytes.count) }
        guard bytes[0] == Self.startByte else { throw .badStart(bytes[0]) }
        guard bytes[19] == Self.endByte else { throw .badEnd(bytes[19]) }
        let expected = Self.checksum(of: bytes[0...17])
        guard bytes[18] == expected else { throw .badChecksum(expected: expected, found: bytes[18]) }
        dataID = bytes[1]
        payload = Array(bytes[Self.payloadRange])
    }

    public init(hex: String) throws(PacketError) {
        try self.init(bytes: Self.bytes(fromHex: hex))
    }

    public var checksum: UInt8 {
        Self.checksum(of: [Self.startByte, dataID] + payload)
    }

    public var bytes: [UInt8] {
        [Self.startByte, dataID] + payload + [checksum, Self.endByte]
    }

    public var hex: String {
        Self.hex(bytes)
    }

    // Reads a byte by its absolute position in the 20-byte packet.
    public subscript(index: Int) -> UInt8 {
        bytes[index]
    }

    // 255 minus the sum of bytes 0 to 17, mod 256.
    public static func checksum(of bytes: some Sequence<UInt8>) -> UInt8 {
        255 - bytes.reduce(0, &+)
    }

    public static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { byteHex($0) }.joined(separator: " ")
    }

    public static func byteHex(_ byte: UInt8) -> String {
        let digits = String(byte, radix: 16, uppercase: true)
        return byte < 0x10 ? "0" + digits : digits
    }

    // Accepts pairs of hex digits, with or without whitespace between bytes.
    public static func bytes(fromHex hex: String) throws(PacketError) -> [UInt8] {
        let digits = Array(hex.filter { !$0.isWhitespace })
        guard digits.count.isMultiple(of: 2) else { throw .invalidHex }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(digits.count / 2)
        for index in stride(from: 0, to: digits.count, by: 2) {
            guard let byte = UInt8(String(digits[index...index + 1]), radix: 16) else { throw .invalidHex }
            bytes.append(byte)
        }
        return bytes
    }
}

public enum PacketError: Error, Hashable, Sendable {
    case invalidHex
    case wrongLength(Int)
    case badStart(UInt8)
    case badEnd(UInt8)
    case badChecksum(expected: UInt8, found: UInt8)
}
