import Testing
@testable import BikeProtocol

// Vectors from the first on-bike capture that are safe to publish. Anything that identified the bike or
// held one of its own readings was replaced with a generic value.
private struct Vector: Sendable, CustomTestStringConvertible {
    let name: String
    let chunks: [[UInt8]]
    let events: [N112ParseEvent]

    var testDescription: String { name }
}

private let kmh = N112DistanceUnit.kilometres

private let vectors: [Vector] = [
    Vector(name: "cluster event and heartbeat", chunks: [[0x45, 0x02, 0x57, 0x30, 0x56, 0x02]], events: [
        .record(.warning(0x02)), .record(.raw(tag: .clusterEvent, bytes: [0x57, 0x30])), .record(.raw(tag: .heartbeat, bytes: [0x56, 0x02])),
    ]),
    Vector(name: "speed and rpm, engine off", chunks: [[0x41, 0x00, 0x00, 0x52, 0x00, 0x00]], events: [
        .record(.speed(N112Speed(raw: 0, unit: kmh))), .record(.rpm(0)),
    ]),
    Vector(name: "heartbeat only", chunks: [[0x56, 0x02]], events: [
        .record(.raw(tag: .heartbeat, bytes: [0x56, 0x02])),
    ]),
    Vector(name: "warning and heartbeat", chunks: [[0x45, 0x00, 0x56, 0x02]], events: [
        .record(.warning(0x00)), .record(.raw(tag: .heartbeat, bytes: [0x56, 0x02])),
    ]),
    Vector(name: "rpm rising at start", chunks: [[0x41, 0x00, 0x00, 0x52, 0x03, 0xE8]], events: [
        .record(.speed(N112Speed(raw: 0, unit: kmh))), .record(.rpm(1_000)),
    ]),
    Vector(name: "idle rpm", chunks: [[0x41, 0x00, 0x00, 0x52, 0x06, 0xD6]], events: [
        .record(.speed(N112Speed(raw: 0, unit: kmh))), .record(.rpm(1_750)),
    ]),
    Vector(name: "gear one", chunks: [[0x45, 0x02, 0x50, 0x01, 0x56, 0x02]], events: [
        .record(.warning(0x02)), .record(.gear(1)), .record(.raw(tag: .heartbeat, bytes: [0x56, 0x02])),
    ]),
    Vector(name: "moving with average", chunks: [[0x5A, 0x0C, 0x00, 0x41, 0x07, 0x00, 0x52, 0x06, 0xD6]], events: [
        .record(.averageSpeed(N112Speed(raw: 12, unit: kmh))), .record(.speed(N112Speed(raw: 7, unit: kmh))), .record(.rpm(1_750)),
    ]),
    Vector(name: "gear neutral", chunks: [[0x45, 0x00, 0x50, 0x00, 0x56, 0x02]], events: [
        .record(.warning(0x00)), .record(.gear(N112Record.neutralGear)), .record(.raw(tag: .heartbeat, bytes: [0x56, 0x02])),
    ]),
    Vector(name: "best 0-60 record, generic value", chunks: [[0x51, 0x50, 0x00]], events: [
        .record(.raw(tag: .bestZeroToSixty, bytes: [0x51, 0x50, 0x00])),
    ]),
    Vector(name: "cluster event F0", chunks: [[0x57, 0xF0]], events: [
        .record(.raw(tag: .clusterEvent, bytes: [0x57, 0xF0])),
    ]),
    Vector(name: "split across chunks", chunks: [[0x41, 0x07], [0x00, 0x52, 0x06, 0xD6]], events: [
        .record(.speed(N112Speed(raw: 7, unit: kmh))), .record(.rpm(1_750)),
    ]),
    Vector(name: "unknown lead byte", chunks: [[0x56, 0x02, 0x0F, 0x5B, 0x04]], events: [
        .record(.raw(tag: .heartbeat, bytes: [0x56, 0x02])), .unparsed([0x0F, 0x5B, 0x04]),
    ]),
    Vector(name: "generic snapshot after start", chunks: [[0x54, 0x00, 0x4F, 0x00, 0x30, 0x39, 0x00, 0x46, 0x08, 0x44, 0x00, 0x00, 0x53, 0x00, 0x45, 0x00, 0x49, 0x64, 0x00]], events: [
        .record(.raw(tag: .tlTr, bytes: [0x54, 0x00])),
        .record(.odometer(N112Odometer(raw: 12_345, unit: kmh))),
        .record(.fuel(rawBars: 8)),
        .record(.raw(tag: .serviceReminder, bytes: [0x44, 0x00, 0x00])),
        .record(.raw(tag: .serviceDue, bytes: [0x53, 0x00])),
        .record(.warning(0x00)),
        .record(.topSpeed(kilometresPerHour: 100, ignoredByte: 0)),
    ]),
]

@Suite struct N112CaptureVectorTests {
    @Test(arguments: vectors)
    fileprivate func vectorParsesToItsRecords(_ vector: Vector) {
        var parser = N112StreamParser()
        #expect(vector.chunks.flatMap { parser.consume($0) } == vector.events)
        #expect(parser.pendingByteCount == 0)
    }

    @Test func odometerIsTenthsOfAKilometre() throws {
        var parser = N112StreamParser()
        guard case .record(.odometer(let odometer)) = try #require(parser.consume([0x4F, 0x00, 0x30, 0x39, 0x00]).first) else {
            Issue.record()
            return
        }
        #expect(odometer.kilometres() == 1_234.5)
    }
}

private let syntheticUniqueID: [UInt8] = [0x55, 0xA1, 0xB2, 0xC3, 0xD4, 0xE5, 0xF6, 0x17, 0x28]
private let uniqueIDStream: [UInt8] = [0x51, 0x50, 0x00] + syntheticUniqueID + [0x57, 0xF0, 0x56, 0x02]

@Suite struct N112UniqueIDOffsetTests {
    @Test func findsThePayloadInsideOneChunk() {
        let parser = N112StreamParser()
        #expect(parser.uniqueIDOffsets(in: uniqueIDStream) == Array(4...11))
    }

    @Test func findsNothingWithoutAUniqueIDRecord() {
        let parser = N112StreamParser()
        #expect(parser.uniqueIDOffsets(in: [0x41, 0x07, 0x00, 0x52, 0x55, 0x55]).isEmpty)
    }

    @Test(arguments: 1..<uniqueIDStream.count)
    func coversEveryPayloadByteWhenSplit(boundary: Int) {
        var parser = N112StreamParser()
        let first = Array(uniqueIDStream[..<boundary])
        let second = Array(uniqueIDStream[boundary...])
        let firstOffsets = parser.uniqueIDOffsets(in: first)
        _ = parser.consume(first)
        let secondOffsets = parser.uniqueIDOffsets(in: second).map { $0 + boundary }
        #expect(firstOffsets + secondOffsets == Array(4...11))
    }

    @Test func coversEveryPayloadByteInOneByteChunks() {
        var parser = N112StreamParser()
        var masked: [Int] = []
        for (index, byte) in uniqueIDStream.enumerated() {
            masked += parser.uniqueIDOffsets(in: [byte]).map { $0 + index }
            _ = parser.consume([byte])
        }
        #expect(masked == Array(4...11))
    }
}
