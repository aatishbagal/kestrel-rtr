import Testing
@testable import BikeProtocol

@Suite struct RidingModeTests {
    @Test(arguments: [
        (UInt8(0x01), RidingMode.urban, "Urban"),
        (0x02, .sport, "Sport"),
        (0x03, .rain, "Rain"),
    ])
    func knownValuesHaveTheirLabels(raw: UInt8, mode: RidingMode, title: String) {
        #expect(RidingMode(raw: raw) == mode)
        #expect(mode.raw == raw)
        #expect(mode.title == title)
        #expect(mode.isKnown)
    }

    @Test(arguments: [UInt8(0x00), 0x04, 0x7F, 0xFF])
    func anyOtherValueIsUnknownWithoutALabel(raw: UInt8) {
        let mode = RidingMode(raw: raw)
        #expect(mode == .unknown(raw))
        #expect(mode.raw == raw)
        #expect(mode.title == nil)
        #expect(!mode.isKnown)
    }

    @Test func decodedFromTheHeartbeatRecordOnly() {
        var parser = N112StreamParser()
        let events = parser.consume([0x45, 0x00, 0x56, 0x03, 0x50, 0x01, 0x56, 0x09])
        let modes = events.compactMap { event -> RidingMode? in
            if case .record(let record) = event { record.ridingMode } else { nil }
        }
        #expect(modes == [.rain, .unknown(0x09)])
        #expect(N112Record.gear(2).ridingMode == nil)
        #expect(N112Record.raw(tag: .clusterEvent, bytes: [0x57, 0x02]).ridingMode == nil)
    }
}

@Suite struct RiderNameTests {
    private func problem(_ input: String) -> RiderName.Problem? {
        if case .failure(let problem) = RiderName.validate(input) { problem } else { nil }
    }

    @Test func acceptsLettersDigitsAndSingleSpaces() throws {
        #expect(try RiderName(validating: "Rider").text == "Rider")
        #expect(try RiderName(validating: "Rider 2").text == "Rider 2")
        #expect(try RiderName(validating: "R1").count == 2)
    }

    @Test func trimsAndCollapsesSpaces() throws {
        #expect(try RiderName(validating: "   Test    Rider  ").text == "Test Rider")
        #expect(RiderName.count(of: "  Test   Rider ") == 10)
    }

    @Test func sixteenCharactersAreTheLimit() throws {
        #expect(RiderName.maximumLength == 16)
        #expect(try RiderName(validating: "Test Riders").count == 11)
        #expect(try RiderName(validating: "ABCDEFGHIJKLMNOP").count == 16)
        #expect(problem("ABCDEFGHIJKLMNOPQ") == .tooLong(count: 17))
        #expect(problem("Test Rider Number") == .tooLong(count: 17))
    }

    @Test func builderBytesForTheLongestName() throws {
        let bytes = N112Builders.riderName(try RiderName(validating: "ABCDEFGHIJKLMNOP"))
        #expect(bytes == [0x4D] + Array(0x41...0x50) + [0x24])
    }

    @Test func emptyIsRefused() {
        #expect(problem("") == .empty)
        #expect(problem("     ") == .empty)
    }

    @Test(arguments: ["Rider$", "Ri-der", "Rider!", "Rid\u{1}er", "Rider\n", "Ri\ter", "Ridér", "Rider.", "R_der", "\u{7F}"])
    func forbiddenCharactersAreRefusedNotReplaced(_ input: String) {
        #expect(problem(input) == .forbiddenCharacters)
    }

    @Test func messagesArePlain() {
        #expect(RiderName.Problem.empty.message == "Enter a name.")
        #expect(RiderName.Problem.tooLong(count: 17).message == "Use 16 characters or fewer.")
        #expect(RiderName.Problem.forbiddenCharacters.message == "Use letters, digits and single spaces only.")
    }

    @Test func builderBytesForRider() throws {
        #expect(N112Builders.riderName(try RiderName(validating: "Rider")) == [0x4D, 0x52, 0x69, 0x64, 0x65, 0x72, 0x24])
    }

    @Test func builderBytesForANameWithASpace() throws {
        let bytes = N112Builders.riderName(try RiderName(validating: " Test  Rider "))
        #expect(bytes == [0x4D, 0x54, 0x65, 0x73, 0x74, 0x20, 0x52, 0x69, 0x64, 0x65, 0x72, 0x24])
        #expect(bytes.filter { $0 == 0x24 }.count == 1)
    }

    @Test func descriptionsNeverShowTheText() throws {
        let name = try RiderName(validating: "Test Rider")
        #expect(String(describing: name) == "rider name, 10 characters")
        #expect(String(reflecting: name) == "rider name, 10 characters")
        var dumped = ""
        dump(name, to: &dumped)
        #expect(!dumped.contains("Test"))
        #expect(!"\(name)".contains("Rider"))
    }
}
