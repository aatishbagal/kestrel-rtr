// Models the 20-byte 5B...FF checksummed frame family, not the N112 (service 5500) family.
import Testing
@testable import BikeProtocol

@Suite struct ChecksumTests {
    @Test func isTwoFiftyFiveMinusTheByteSum() {
        #expect(Packet.checksum(of: [0x5B, 0x4A]) == 255 - 0xA5)
        #expect(Packet.checksum(of: []) == 255)
    }

    @Test func wrapsTheSumModulo256() {
        #expect(Packet.checksum(of: [0xFF, 0x01]) == 255)
        let sum = (255 * 18) % 256
        #expect(Int(Packet.checksum(of: Array(repeating: 0xFF, count: 18))) == 255 - sum)
    }

    @Test func coversOnlyBytesZeroToSeventeen() throws {
        let packet = try #require(Packet(dataID: 0x4A, payload: [1, 2, 3]))
        let bytes = packet.bytes
        #expect(bytes[18] == Packet.checksum(of: bytes[0...17]))
        let sum = (0x5B + 0x4A + 1 + 2 + 3) % 256
        #expect(Int(bytes[18]) == 255 - sum)
    }
}

@Suite struct PacketTests {
    @Test func framesTwentyBytes() throws {
        let packet = try #require(Packet(dataID: 0x10, payload: [0xAB]))
        let bytes = packet.bytes
        #expect(bytes.count == 20)
        #expect(bytes.first == 0x5B)
        #expect(bytes.last == 0xFF)
        #expect(bytes[1] == 0x10)
        #expect(bytes[2] == 0xAB)
        #expect(bytes[3...17].allSatisfy { $0 == 0 })
    }

    @Test func rejectsPayloadsOverSixteenBytes() {
        #expect(Packet(dataID: 0x10, payload: Array(repeating: 1, count: 16)) != nil)
        #expect(Packet(dataID: 0x10, payload: Array(repeating: 1, count: 17)) == nil)
    }

    @Test func placesFieldsByAbsolutePosition() {
        let packet = Packet(dataID: 0x4A, fields: [2: 0x01, 11: 0x04, 17: 0x09])
        #expect(packet[2] == 0x01)
        #expect(packet[11] == 0x04)
        #expect(packet[17] == 0x09)
        #expect(packet.payload.count == 16)
    }

    @Test(arguments: [UInt8(0x00), 0x10, 0x4A, 0x5A, 0x4F, 0xFF])
    func roundTripsThroughHex(dataID: UInt8) throws {
        let payload = (0..<16).map { UInt8(truncatingIfNeeded: Int(dataID) &* 7 &+ $0 &* 31) }
        let packet = try #require(Packet(dataID: dataID, payload: payload))
        let decoded = try Packet(hex: packet.hex)
        #expect(decoded == packet)
        #expect(decoded.hex == packet.hex)
        #expect(decoded.bytes == packet.bytes)
    }

    @Test func formatsHexAsSpacedUppercasePairs() throws {
        let packet = try #require(Packet(dataID: 0x0A, payload: [0x0F, 0xC0]))
        #expect(packet.hex.hasPrefix("5B 0A 0F C0 00"))
        #expect(packet.hex.hasSuffix("FF"))
        #expect(packet.hex.count == 20 * 3 - 1)
    }

    @Test func parsesHexWithoutSpacesOrInLowercase() throws {
        let packet = try #require(Packet(dataID: 0x4A, payload: [0x04]))
        let compact = String(packet.hex.filter { $0 != " " }).lowercased()
        #expect(try Packet(hex: compact) == packet)
    }

    @Test func rejectsMalformedHex() {
        #expect(throws: PacketError.invalidHex) { try Packet.bytes(fromHex: "5B 4") }
        #expect(throws: PacketError.invalidHex) { try Packet.bytes(fromHex: "5B ZZ") }
        #expect(throws: PacketError.wrongLength(2)) { try Packet(hex: "5B 4A") }
    }

    @Test func rejectsBadFraming() throws {
        let bytes = try #require(Packet(dataID: 0x4A)).bytes

        var badStart = bytes
        badStart[0] = 0x00
        #expect(throws: PacketError.badStart(0x00)) { try Packet(bytes: badStart) }

        var badEnd = bytes
        badEnd[19] = 0xFE
        #expect(throws: PacketError.badEnd(0xFE)) { try Packet(bytes: badEnd) }

        var badChecksum = bytes
        badChecksum[18] &+= 1
        #expect(throws: PacketError.badChecksum(expected: bytes[18], found: bytes[18] &+ 1)) { try Packet(bytes: badChecksum) }
    }
}

@Suite struct ClusterMessageTests {
    @Test func phoneStatusPutsNetworkTypeInByteEleven() {
        let message = PhoneStatusMessage(hour: 9, minute: 23, day: 2, month: 10, year: 2026, networkType: 0x2A)
        let packet = message.packet
        #expect(packet.dataID == 0x4A)
        #expect(packet[11] == 0x2A)
        #expect(PhoneStatusMessage(packet) == message)
    }

    @Test func navigationRoundTrips() {
        let message = NavigationMessage(pictogramID: 0xC8, distanceToTurnMetres: 1_250, remainingDistanceMetres: 10_300, arrivalHour: 21, arrivalMinute: 5)
        let packet = message.packet
        #expect(packet.dataID == 0x5A)
        #expect(packet[2] == 0x4E)
        #expect(packet[3] == 0xC8)
        #expect(NavigationMessage(packet) == message)
    }

    @Test func telemetryRoundTrips() {
        let message = TelemetryMessage(speedKmh: 87, rpm: 9_850, gear: 5)
        #expect(TelemetryMessage(message.packet) == message)
        #expect(TelemetryMessage(NavigationMessage().packet) == nil)
    }

    @Test func shortTextRowFitsOnePacket() throws {
        let packets = TextRowMessage(text: "Pune Bypass").packets
        #expect(packets.count == 1)
        let part = try #require(TextRowMessage.Part(packets[0]))
        #expect(part.index == 0)
        #expect(part.count == 1)
        #expect(String(decoding: part.bytes, as: UTF8.self) == "Pune Bypass")
    }

    @Test func seventeenCharacterRowSplitsAcrossPackets() throws {
        let text = "abcdefghijklmnopq"
        let packets = TextRowMessage(text: text, dataID: 0x4C).packets
        #expect(packets.count == 2)
        #expect(packets.allSatisfy { $0.dataID == 0x4C })
        let parts = try packets.map { try #require(TextRowMessage.Part($0)) }
        #expect(parts.map(\.index) == [0, 1])
        #expect(parts.allSatisfy { $0.count == 2 })
        #expect(String(decoding: parts.flatMap(\.bytes), as: UTF8.self) == text)
    }

    @Test func nonASCIITextIsSentAsUTF8() throws {
        let text = "नमस्ते पुणे"
        let message = TextRowMessage(text: text)
        #expect(message.utf8Length > text.count)
        let parts = try message.packets.map { try #require(TextRowMessage.Part($0)) }
        #expect(String(decoding: parts.flatMap(\.bytes), as: UTF8.self) == text)
    }

    @Test func classifiesKnownDataIDs() {
        #expect(PacketKind(dataID: 0x4A) == .phoneStatus)
        #expect(PacketKind(dataID: 0x5A) == .navigation)
        #expect(PacketKind(dataID: 0x63) == .text)
        #expect(PacketKind(dataID: 0x19) == .telemetry)
        #expect(PacketKind(dataID: 0x00) == .unknown)
    }
}
