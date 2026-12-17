import Testing
@testable import BikeProtocol

private let speed42: [UInt8] = [0x41, 42, 0]
private let rpm6150: [UInt8] = [0x52, 0x18, 0x06]
private let thirdGear: [UInt8] = [0x50, 3]
private let odometer: [UInt8] = [0x4F, 0x01, 0xE2, 0x40, 0]
private let fuelFive: [UInt8] = [0x46, 5]
private let mixedStream = speed42 + rpm6150 + thirdGear + odometer + fuelFive

private func parseAll(_ chunks: [[UInt8]]) -> [N112ParseEvent] {
    var parser = N112StreamParser()
    return chunks.flatMap { parser.consume($0) }
}

private let expectedMixed: [N112ParseEvent] = [
    .record(.speed(N112Speed(raw: 42, unit: .kilometres))),
    .record(.rpm(6150)),
    .record(.gear(3)),
    .record(.odometer(N112Odometer(raw: 123_456, unit: .kilometres))),
    .record(.fuel(rawBars: 5)),
]

@Suite struct N112TagTests {
    @Test func lengthsIncludeTheTagByte() {
        let expected: [UInt8: Int] = [
            0x41: 3, 0x54: 2, 0x4F: 5, 0x46: 2, 0x44: 3, 0x45: 2, 0x52: 3, 0x5A: 3, 0x49: 3, 0x51: 3,
            0x50: 2, 0x42: 2, 0x59: 2, 0x4C: 2, 0x57: 2, 0x4A: 19, 0x4B: 19, 0x53: 2, 0x55: 9, 0x43: 3, 0x56: 2,
        ]
        #expect(Set(N112Tag.allCases.map(\.rawValue)) == Set(expected.keys))
        for tag in N112Tag.allCases {
            #expect(tag.recordLength == expected[tag.rawValue], "\(tag)")
        }
    }

    @Test func mileageTagIsNotKnown() {
        #expect(N112Tag(rawValue: 0x47) == nil)
    }
}

@Suite struct N112StreamParserTests {
    @Test func parsesSeveralRecordsInOneChunk() {
        #expect(parseAll([mixedStream]) == expectedMixed)
    }

    @Test func parsesBackToBackRecordsOfTheSameTag() {
        let events = parseAll([[0x41, 10, 0, 0x41, 11, 0, 0x41, 12, 0]])
        #expect(events == [10, 11, 12].map { .record(.speed(N112Speed(raw: $0, unit: .kilometres))) })
    }

    @Test(arguments: 1..<mixedStream.count)
    func splitsAtEveryBoundary(boundary: Int) {
        let chunks = [Array(mixedStream[..<boundary]), Array(mixedStream[boundary...])]
        #expect(parseAll(chunks) == expectedMixed)
    }

    @Test func survivesOneByteChunks() {
        #expect(parseAll(mixedStream.map { [$0] }) == expectedMixed)
    }

    @Test func buffersAnIncompleteRecord() {
        var parser = N112StreamParser()
        #expect(parser.consume(speed42 + [0x4F, 0x01]).count == 1)
        #expect(parser.pendingByteCount == 2)
        #expect(parser.consume([0xE2, 0x40, 0]) == [.record(.odometer(N112Odometer(raw: 123_456, unit: .kilometres)))])
        #expect(parser.pendingByteCount == 0)
    }

    @Test func emptyChunkYieldsNothing() {
        var parser = N112StreamParser()
        #expect(parser.consume([]).isEmpty)
    }

    @Test func unknownLeadByteIsReportedNotResynced() {
        var parser = N112StreamParser()
        let events = parser.consume(speed42 + [0x9B, 0xF2, 0x41, 7, 0])
        #expect(events == [
            .record(.speed(N112Speed(raw: 42, unit: .kilometres))),
            .unparsed([0x9B, 0xF2, 0x41, 7, 0]),
        ])
        #expect(parser.pendingByteCount == 0)
        #expect(parser.consume(thirdGear) == [.record(.gear(3))])
    }

    @Test func lowercaseTagIsUnparsed() {
        #expect(parseAll([[0x61, 42, 0]]) == [.unparsed([0x61, 42, 0])])
    }

    @Test func unknownByteAfterBufferedPartialReportsTheWholeRun() {
        var parser = N112StreamParser()
        #expect(parser.consume([0x52, 0x18]).isEmpty)
        #expect(parser.consume([0x06, 0x00, 0x01]) == [.record(.rpm(6150)), .unparsed([0x00, 0x01])])
    }

    @Test func resetDropsPartialRecord() {
        var parser = N112StreamParser()
        _ = parser.consume([0x4F, 0x01])
        parser.reset()
        #expect(parser.consume(thirdGear) == [.record(.gear(3))])
    }
}

@Suite struct N112DecodingTests {
    private func record(_ bytes: [UInt8]) -> N112Record? {
        guard case .record(let record) = parseAll([bytes]).first else { return nil }
        return record
    }

    @Test func speedNoReadingSentinel() throws {
        guard case .speed(let speed) = try #require(record([0x41, 0xFF, 0])) else { Issue.record(); return }
        #expect(speed.isNoReading)
        #expect(speed.kilometresPerHour == nil)
    }

    @Test func speedInMilesIsConverted() throws {
        guard case .speed(let speed) = try #require(record([0x41, 50, 1])) else { Issue.record(); return }
        #expect(speed.unit == .miles)
        #expect(abs(try #require(speed.kilometresPerHour) - 80.467) < 0.01)
    }

    @Test func speedWithUnknownUnitHasNoKilometres() throws {
        guard case .speed(let speed) = try #require(record([0x41, 50, 7])) else { Issue.record(); return }
        #expect(speed.unit == .unknown(7))
        #expect(speed.kilometresPerHour == nil)
    }

    @Test func rpmIsBigEndianAndUnsigned() {
        #expect(record([0x52, 0x00, 0x01]) == .rpm(1))
        #expect(record([0x52, 0x01, 0x00]) == .rpm(256))
        #expect(record([0x52, 0x90, 0x00]) == .rpm(36_864))
    }

    @Test func neutralVersusEngagedGear() {
        #expect(record([0x50, 0]) == .gear(N112Record.neutralGear))
        #expect(record([0x50, 1]) == .gear(1))
        #expect(record([0x50, 5]) == .gear(5))
    }

    @Test func odometerDefaultScaleIsTenths() throws {
        guard case .odometer(let odometer) = try #require(record(odometer)) else { Issue.record(); return }
        #expect(odometer.raw == 123_456)
        #expect(odometer.kilometres() == 12_345.6)
    }

    @Test func odometerAlternativeWholeKilometreScale() throws {
        guard case .odometer(let odometer) = try #require(record(odometer)) else { Issue.record(); return }
        #expect(odometer.kilometres(rawUnitsPerKilometre: 1) == 123_456)
    }

    @Test func odometerOnlyConvertsTheKilometreFlag() throws {
        for flag: UInt8 in [1, 2, 0xFF] {
            guard case .odometer(let odometer) = try #require(record([0x4F, 0x00, 0x03, 0xE8, flag])) else { Issue.record(); return }
            #expect(odometer.raw == 1_000)
            #expect(odometer.unit.flag == flag)
            #expect(odometer.kilometres() == nil)
        }
    }

    @Test func odometerUsesAllThreeBytes() throws {
        guard case .odometer(let odometer) = try #require(record([0x4F, 0xFF, 0xFF, 0xFF, 0])) else { Issue.record(); return }
        #expect(odometer.raw == 16_777_215)
    }

    @Test func fuelRawBarsAndNoReading() {
        #expect(record([0x46, 0]) == .fuel(rawBars: 0))
        #expect(record([0x46, 9]) == .fuel(rawBars: 9))
        #expect(record([0x46, 0xFF]) == .fuel(rawBars: nil))
    }

    @Test func distanceToEmptyTopAndAverageSpeed() {
        #expect(record([0x43, 0x01, 0x2C]) == .distanceToEmpty(300))
        #expect(record([0x49, 118, 0]) == .topSpeed(kilometresPerHour: 118, ignoredByte: 0))
        #expect(record([0x49, 118, 7]) == .topSpeed(kilometresPerHour: 118, ignoredByte: 7))
        #expect(record([0x5A, 37, 0]) == .averageSpeed(N112Speed(raw: 37, unit: .kilometres)))
    }

    @Test func warningAndButtonStayRaw() {
        #expect(record([0x45, 0x02]) == .warning(0x02))
        #expect(record([0x59, 0x01]) == .handlebarButton(0x01))
    }

    @Test func otherTagsAreKeptRaw() {
        let text: [UInt8] = [0x4A] + Array(repeating: 0x41, count: 18)
        #expect(record(text) == .raw(tag: .textJ, bytes: text))
        #expect(record([0x56, 0x00]) == .raw(tag: .heartbeat, bytes: [0x56, 0x00]))
        #expect(record([0x57, 0x51]) == .raw(tag: .clusterEvent, bytes: [0x57, 0x51]))
    }
}

@Suite struct N112BuilderTests {
    @Test func fixedRecords() {
        #expect(N112Builders.startTelemetry == [0x57, 0x11])
        #expect(N112Builders.keepAlive == [0x4C, 0x5B])
    }

    @Test func deviceNameIsTaggedAndTerminated() {
        #expect(N112Builders.deviceName("RTR") == [0x56, 0x52, 0x54, 0x52, 0x24])
    }

    @Test func emptyDeviceNameFallsBack() {
        #expect(N112Builders.deviceName("   ") == [0x56] + Array("APACHE".utf8) + [0x24])
    }

    @Test func namesAreLimitedToSixteenCharacters() {
        let long = String(repeating: "K", count: 30)
        let device = N112Builders.deviceName(long)
        let rider = N112Builders.riderName(long)
        #expect(device.count == 18)
        #expect(rider.count == 18)
        #expect(rider.first == 0x4D)
        #expect(rider.last == 0x24)
        #expect(rider.dropFirst().dropLast().allSatisfy { $0 == 0x4B })
        #expect(N112Builders.riderName(String(repeating: "K", count: 16)).count == 18)
    }

    @Test func nonASCIIAndTerminatorAreReplaced() {
        #expect(N112Builders.riderName("A$é\u{1}") == [0x4D, 0x41, 0x3F, 0x3F, 0x3F, 0x24])
    }

    @Test func terminatorAppearsOnlyAtTheEnd() {
        let record = N112Builders.riderName("pay $5 now")
        #expect(record.filter { $0 == 0x24 }.count == 1)
        #expect(record.last == 0x24)
    }

    @Test func phoneStatusLayout() {
        let status = N112PhoneStatus(signalBars: 3, batteryBars: 4, missedCalls: 2, unreadMessages: 7, network: .lte)
        #expect(N112Builders.phoneStatus(status) == [0x58, 3, 4, 2, 7, 3])
    }

    @Test func phoneStatusClampsFields() {
        let status = N112PhoneStatus(signalBars: 9, batteryBars: -1, missedCalls: 400, unreadMessages: -3, network: .none)
        #expect(N112Builders.phoneStatus(status) == [0x58, 4, 0, 255, 0, 0])
    }

    @Test(arguments: [
        (N112NetworkType.none, UInt8(0), UInt8(0)),
        (.twoG, 1, 1),
        (.threeG, 2, 2),
        (.lte, 3, 3),
        (.fiveG, 0, 3),
    ])
    func networkPolicies(type: N112NetworkType, official: UInt8, topClass: UInt8) {
        let status = N112PhoneStatus(signalBars: 4, batteryBars: 5, network: type)
        #expect(N112Builders.phoneStatus(status, policy: .officialApp)[5] == official)
        #expect(N112Builders.phoneStatus(status, policy: .topClassForLTEAndFiveG)[5] == topClass)
    }

    @Test func defaultPolicyIsTheOfficialApp() {
        #expect(N112NetworkPolicy.current == .officialApp)
        let status = N112PhoneStatus(signalBars: 4, batteryBars: 5, network: .fiveG)
        #expect(N112Builders.phoneStatus(status)[5] == 0)
    }

    @Test(arguments: [(0, 0), (9, 0), (10, 1), (19, 1), (20, 2), (39, 2), (40, 3), (59, 3), (60, 4), (79, 4), (80, 5), (100, 5)])
    func batteryBarsFromPercent(percent: Int, bars: Int) {
        #expect(N112PhoneStatus.batteryBars(percent: percent) == bars)
    }

    @Test(arguments: [
        (0, 5, [UInt8(0x48), 12, 5, 0]),
        (9, 30, [0x48, 9, 30, 0]),
        (12, 0, [0x48, 12, 0, 1]),
        (13, 45, [0x48, 1, 45, 1]),
        (23, 59, [0x48, 11, 59, 1]),
    ])
    func timeIsTwelveHourWithPMFlag(hour: Int, minute: Int, bytes: [UInt8]) {
        #expect(N112Builders.time(hour: hour, minute: minute) == bytes)
    }

    @Test func timeRejectsOutOfRangeValues() {
        #expect(N112Builders.time(hour: 24, minute: 0) == nil)
        #expect(N112Builders.time(hour: 10, minute: 60) == nil)
    }

    @Test func openingSequenceOrder() throws {
        let status = N112PhoneStatus(signalBars: 4, batteryBars: 5, network: .lte)
        let sequence = try #require(N112Builders.openingSequence(deviceName: "RTR", status: status, hour: 18, minute: 30, riderName: "Ash"))
        #expect(sequence.map(\.first) == [0x56, 0x58, 0x58, 0x58, 0x57, 0x48, 0x48, 0x4D, 0x48, 0x4D])
        #expect(sequence[4] == N112Builders.startTelemetry)
        #expect(sequence[5] == [0x48, 6, 30, 1])
    }
}
