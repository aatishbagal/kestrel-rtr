import Foundation
import Testing
import BikeProtocol
@testable import BikeKit

private let writeID = BikeWritePolicy.characteristic
private let forbidden: [BikeCharacteristicID] = [
    BikeCharacteristicID(service: BLEBikeService.n112Service, characteristic: "00005503-D102-11E1-9B23-000240198212"),
    BikeCharacteristicID(service: "F000FFD0-0451-4000-B000-000000000000", characteristic: "F000FFD1-0451-4000-B000-000000000000"),
    BikeCharacteristicID(service: "F000FFD0-0451-4000-B000-000000000000", characteristic: "F000FFD0-0451-4000-B000-000000000000"),
    BikeCharacteristicID(service: "1800", characteristic: "2A00"),
    BikeCharacteristicID(service: "1800", characteristic: "2A01"),
    BLEBikeService.notifyCharacteristic,
    BLEBikeService.readOnlyInfoCharacteristic,
    BikeCharacteristicID(service: BLEBikeService.deviceInformationService, characteristic: "2A24"),
    BikeCharacteristicID(service: "F000FFD0-0451-4000-B000-000000000000", characteristic: "00005502-D102-11E1-9B23-000240198212"),
]

@MainActor
private func waitUntil(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<300 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

@MainActor
private func sendAndWait(_ harness: Harness, _ step: BikeWriteStep, networkClass: BikeTrialNetworkClass = .zero) async {
    guard let plan = harness.service.plan(step, networkClass: networkClass) else {
        Issue.record("\(step.title) was not available")
        return
    }
    harness.service.send(plan)
    let finished = await waitUntil { harness.service.sendingStep == nil && harness.service.activeWindow == nil }
    #expect(finished)
}

@Suite struct BikeWriteRecordTests {
    @Test func everyRecordMatchesTheApprovedBytes() throws {
        #expect(BikeWriteRecord.deviceName.bytes == [0x56, 0x4B, 0x65, 0x73, 0x74, 0x72, 0x65, 0x6C, 0x24])
        #expect(BikeWriteRecord.phoneStatus(.standard).bytes == [0x58, 0x00, 0x04, 0x00, 0x00, 0x00])
        #expect(BikeWriteRecord.phoneStatus(BikeTrialNetworkClass.three.phoneStatus).bytes == [0x58, 0x00, 0x04, 0x00, 0x00, 0x03])
        #expect(BikeWriteRecord.start.bytes == [0x57, 0x11])
        #expect(BikeWriteRecord.riderName.bytes == [0x4D, 0x52, 0x69, 0x64, 0x65, 0x72, 0x24])
        #expect(BikeWriteRecord.time(try #require(BikeClockTime(hour: 14, minute: 35))).bytes == [0x48, 0x02, 0x23, 0x01])
        #expect(BikeWriteRecord.time(try #require(BikeClockTime(hour: 0, minute: 5))).bytes == [0x48, 0x0C, 0x05, 0x00])
        #expect(BikeWriteRecord.time(try #require(BikeClockTime(hour: 12, minute: 0))).bytes == [0x48, 0x0C, 0x00, 0x01])
        #expect(BikeWriteRecord.time(try #require(BikeClockTime(hour: 19, minute: 37))).bytes == [0x48, 0x07, 0x25, 0x01])
    }

    @Test func everyClockTimeIsAWellFormedTimeRecord() {
        for hour in 0..<24 {
            for minute in 0..<60 {
                guard let bytes = BikeClockTime(hour: hour, minute: minute)?.bytes else {
                    Issue.record("No time record for \(hour):\(minute)")
                    continue
                }
                #expect(bytes.count == 4)
                #expect(bytes[0] == 0x48)
                #expect((1...12).contains(bytes[1]))
                #expect(Int(bytes[2]) == minute)
                #expect(bytes[3] == (hour >= 12 ? 1 : 0))
            }
        }
        #expect(BikeClockTime(hour: 24, minute: 0) == nil)
        #expect(BikeClockTime(hour: 10, minute: 60) == nil)
    }

    @Test func networkClassIsTheLastPhoneStatusByte() {
        for value in BikeTrialNetworkClass.allCases {
            #expect(BikeWriteRecord.phoneStatus(value.phoneStatus).bytes.last == value.rawValue)
        }
        #expect(BikeTrialNetworkClass.allCases.map(\.rawValue) == [0, 3])
    }

    @Test func plansHoldOnlyTheirStepsRecords() throws {
        let date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 18, minute: 7)))
        let phone = try #require(BikeWritePlan(step: .phoneStatus, networkClass: .three, at: date, calendar: .current))
        #expect(phone.records == Array(repeating: .phoneStatus(BikeTrialNetworkClass.three.phoneStatus), count: 3))
        #expect(phone.networkClass == .three)
        let time = try #require(BikeWritePlan(step: .time, networkClass: .three, at: date, calendar: .current))
        #expect(time.records.map(\.bytes) == [[0x48, 0x06, 0x07, 0x01]])
        #expect(time.networkClass == nil)
        for step in BikeWriteStep.allCases {
            let plan = try #require(BikeWritePlan(step: step, networkClass: .zero, at: date, calendar: .current))
            #expect(plan.records.allSatisfy { $0.step == step })
        }
    }

    @Test func policyAllowsOnly5502WithoutResponse() throws {
        try BikeWritePolicy.validate(writeID, type: .withoutResponse)
        #expect(throws: BikeWriteError.writeTypeNotAllowed) { try BikeWritePolicy.validate(writeID, type: .withResponse) }
        for id in forbidden {
            for type in [BikeWriteType.withoutResponse, .withResponse] {
                #expect(throws: BikeWriteError.characteristicNotAllowed(id)) { try BikeWritePolicy.validate(id, type: type) }
            }
        }
    }

    @Test func stepsHaveAFixedOrder() {
        #expect(BikeWriteStep.allCases.map(\.code) == ["V", "X", "START", "H", "M"])
        #expect(BikeWriteStep.deviceName.previous == nil)
        #expect(BikeWriteStep.riderName.previous == .time)
    }
}

@MainActor
@Suite struct BikeWriteGuardTests {
    @Test func refusesEveryCharacteristicExcept5502() {
        let harness = Harness()
        harness.connect()
        for id in forbidden {
            #expect(throws: BikeWriteError.characteristicNotAllowed(id)) { try harness.service.write(.start, to: id) }
        }
        #expect(throws: BikeWriteError.writeTypeNotAllowed) { try harness.service.write(.start, type: .withResponse) }
        #expect(harness.transport.writes.isEmpty)
    }

    @Test func refusesUntilConnectedWithNotifyConfirmed() {
        let harness = Harness()
        #expect(throws: BikeWriteError.notConnected) { try harness.service.write(.deviceName) }
        harness.scanAndFind()
        harness.service.connect(to: harness.service.advertisements[0])
        #expect(throws: BikeWriteError.notConnected) { try harness.service.write(.deviceName) }
        harness.transport.send(.connected(bikeID))
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        #expect(harness.service.phase == .enablingNotifications)
        #expect(throws: BikeWriteError.notifyNotConfirmed) { try harness.service.write(.deviceName) }
        #expect(!harness.service.isWriteTrialAvailable)
        #expect(harness.service.plan(.deviceName, networkClass: .zero) == nil)
        #expect(harness.transport.writes.isEmpty)

        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
        #expect(throws: Never.self) { try harness.service.write(.deviceName) }
        harness.service.disconnect()
        #expect(throws: BikeWriteError.notConnected) { try harness.service.write(.deviceName) }
        #expect(harness.transport.writes.map(\.bytes) == [BikeWriteRecord.deviceName.bytes])
    }

    @Test func refusesWithoutAWritable5502() {
        let harness = Harness()
        harness.connectToNotify()
        let without5502 = gatt.map { service in
            BikeGATTService(uuid: service.uuid, characteristics: service.characteristics.filter { $0.uuid != writeID.characteristic })
        }
        let other = Harness()
        other.scanAndFind()
        other.service.connect(to: other.service.advertisements[0])
        other.transport.send(.connected(bikeID))
        other.transport.send(.discoveredGATT(bikeID, .success(without5502)))
        other.transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
        #expect(throws: BikeWriteError.characteristicMissing) { try other.service.write(.deviceName) }
        #expect(other.transport.writes.isEmpty)
    }

    @Test func refusesWhenCoreBluetoothIsNotReadyAndDoesNotQueue() async {
        let harness = Harness()
        harness.connect()
        harness.transport.isReadyToWrite = false
        #expect(throws: BikeWriteError.notReady) { try harness.service.write(.deviceName) }
        harness.transport.isReadyToWrite = true
        try? await Task.sleep(for: .milliseconds(100))
        #expect(harness.transport.writes.isEmpty)
        #expect(harness.service.openSession?.haltReason != nil)
        #expect(throws: BikeWriteError.trialStopped) { try harness.service.write(.deviceName) }
        #expect(harness.transport.writes.isEmpty)
        #expect(harness.service.failure?.contains("CoreBluetooth is not ready") == true)
    }

    @Test func refusesOnTheMockPath() {
        let harness = Harness()
        harness.service.stop()
        let selector = BikeServiceSelector(mock: MockBikeService(), real: harness.service, source: .mock)
        selector.start()
        #expect(throws: BikeWriteError.realSourceNotActive) { try selector.real.write(.deviceName) }
        #expect(!selector.real.isWriteTrialAvailable)

        selector.select(.real)
        harness.connect()
        #expect(selector.real.isWriteTrialAvailable)
        selector.select(.mock)
        #expect(throws: BikeWriteError.realSourceNotActive) { try selector.real.write(.deviceName) }
        #expect(!selector.real.canSend(.deviceName))
        #expect(harness.transport.writes.isEmpty)
        selector.stop()
    }

    @Test func noCodePathWritesTo5503OrTheMaintenanceServiceOrGenericAccess() async {
        let harness = Harness(listeningWindow: .milliseconds(20), phoneStatusGap: .milliseconds(5))
        harness.connect()
        for step in BikeWriteStep.allCases {
            await sendAndWait(harness, step)
        }
        await sendAndWait(harness, .phoneStatus, networkClass: .three)
        for id in forbidden {
            for record in [BikeWriteRecord.deviceName, .phoneStatus(.standard), .start, .riderName] {
                _ = try? harness.service.write(record, to: id)
            }
        }
        harness.service.readInfo()
        harness.service.stopWriteTrial()
        #expect(harness.transport.writes.count == 10)
        #expect(harness.transport.writes.allSatisfy { $0.characteristic == writeID })
        for command in harness.transport.commands {
            switch command {
            case .enableNotifications(_, let id): #expect(id == notifyID)
            case .read(_, let id): #expect(BLEBikeService.infoCharacteristics.map(\.id).contains(id))
            default: break
            }
        }
    }
}

@MainActor
@Suite struct WriteTrialStepTests {
    @Test func stepsGoInOrderOncePerSession() async {
        let harness = Harness(listeningWindow: .milliseconds(30), phoneStatusGap: .milliseconds(5))
        harness.connect()
        let service = harness.service
        #expect(service.canSend(.deviceName))
        for step in BikeWriteStep.allCases.dropFirst() {
            #expect(!service.canSend(step, networkClass: .zero))
            #expect(service.plan(step, networkClass: .zero) == nil)
        }
        for step in BikeWriteStep.allCases {
            await sendAndWait(harness, step)
            #expect(!service.canSend(step, networkClass: step == .phoneStatus ? .zero : nil))
        }
        let sent = harness.transport.writes.map(\.bytes)
        #expect(sent.count == 7)
        #expect(sent[0] == BikeWriteRecord.deviceName.bytes)
        #expect(Array(sent[1...3]) == Array(repeating: BikeWriteRecord.phoneStatus(.standard).bytes, count: 3))
        #expect(sent[4] == [0x57, 0x11])
        #expect(sent[5].first == 0x48 && sent[5].count == 4)
        #expect(sent[6] == BikeWriteRecord.riderName.bytes)
        #expect(service.openSession?.stepsSent == Set(BikeWriteStep.allCases))
        #expect(service.openSession?.windows.map(\.step) == BikeWriteStep.allCases)
    }

    @Test func nothingElseCanBeSentDuringAStepOrItsWindow() async {
        let harness = Harness(listeningWindow: .seconds(30), phoneStatusGap: .milliseconds(5))
        harness.connect()
        let plan = harness.service.plan(.deviceName, networkClass: .zero)!
        harness.service.send(plan)
        harness.service.send(plan)
        #expect(await waitUntil { harness.service.activeWindow != nil })
        #expect(!harness.service.canSend(.phoneStatus, networkClass: .zero))
        #expect(harness.transport.writes.count == 1)
        harness.service.stopWriteTrial()
    }

    @Test func phoneStatusIsSentThreeTimesApart() async {
        let harness = Harness(listeningWindow: .milliseconds(20), phoneStatusGap: .milliseconds(60))
        harness.connect()
        await sendAndWait(harness, .deviceName)
        await sendAndWait(harness, .phoneStatus)
        let writes = harness.service.openSession?.writes.filter { $0.step == .phoneStatus } ?? []
        #expect(writes.count == 3)
        for (earlier, later) in zip(writes, writes.dropFirst()) {
            #expect(later.date.timeIntervalSince(earlier.date) >= 0.05)
        }
        #expect(writes.allSatisfy { $0.accepted && $0.characteristic == writeID.characteristic && $0.outcome == BLEBikeService.acceptedOutcome })
    }

    @Test func eachNetworkClassAtMostOncePerSession() async {
        let harness = Harness(listeningWindow: .milliseconds(20), phoneStatusGap: .milliseconds(5))
        harness.connect()
        await sendAndWait(harness, .deviceName)
        await sendAndWait(harness, .phoneStatus, networkClass: .zero)
        #expect(!harness.service.canSend(.phoneStatus, networkClass: .zero))
        #expect(harness.service.plan(.phoneStatus, networkClass: .zero) == nil)
        #expect(harness.service.canSend(.phoneStatus, networkClass: .three))
        await sendAndWait(harness, .phoneStatus, networkClass: .three)
        #expect(!harness.service.canSend(.phoneStatus, networkClass: .three))
        #expect(harness.service.openSession?.networkClassesSent == [PhoneNetworkClass.none, .fourG])
        #expect(harness.transport.writes.filter { $0.bytes.first == 0x58 }.map { $0.bytes[5] } == [0, 0, 0, 3, 3, 3])

        harness.service.disconnect()
        harness.service.reconnect()
        harness.transport.send(.connected(bikeID))
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
        #expect(harness.service.trialSessions.count == 2)
        #expect(!harness.service.canSend(.phoneStatus, networkClass: .zero))
        await sendAndWait(harness, .deviceName)
        #expect(harness.service.canSend(.phoneStatus, networkClass: .zero))
    }

    @Test func listeningWindowTagsChunksAndFeedsTheParser() async {
        let harness = Harness(listeningWindow: .milliseconds(300), phoneStatusGap: .milliseconds(5))
        harness.connect()
        harness.notify([0x56, 0x00])
        await sendAndWait(harness, .deviceName)

        harness.service.send(harness.service.plan(.phoneStatus, networkClass: .zero)!)
        #expect(await waitUntil { harness.service.activeWindow?.id == 2 })
        harness.notify([0x41, 0x2A, 0x00, 0x52])
        harness.notify([0x0F, 0xA0, 0x0F, 0x5B, 0x04])

        let tagged = await harness.waitForTraffic { $0.direction == .received && $0.note.contains("window 2 after X") }
        #expect(tagged?.bytes == [0x41, 0x2A, 0x00, 0x52])
        #expect(tagged?.origin == .realBike)
        #expect(harness.service.fields[.speed]?.value == "Speed 42 km/h")
        #expect(harness.service.fields[.rpm]?.bytes == [0x52, 0x0F, 0xA0])
        let unparsed = await harness.waitForTraffic { $0.note.hasPrefix("Unparsed bytes") }
        #expect(unparsed?.bytes == [0x0F, 0x5B, 0x04])

        let session = harness.service.openSession
        #expect(session?.received.map(\.window) == [nil, 2, 2])
        #expect(session?.received.last?.bytes == [0x0F, 0xA0, 0x0F, 0x5B, 0x04])
        #expect(session?.decoded[.speed]?.bytes == [0x41, 0x2A, 0x00])
        #expect(await waitUntil { harness.service.activeWindow == nil })
        #expect(harness.service.openSession?.windows.map(\.endedEarly) == [false, false])
    }

    @Test func stopCancelsTheWindowAndDisconnects() async {
        let harness = Harness(listeningWindow: .seconds(30))
        harness.connect()
        harness.service.send(harness.service.plan(.deviceName, networkClass: .zero)!)
        #expect(await waitUntil { harness.service.activeWindow != nil })
        harness.service.stopWriteTrial()
        #expect(harness.service.activeWindow == nil)
        #expect(harness.service.phase == .idle)
        #expect(harness.transport.commands.last == .cancelConnection(bikeID))
        let session = harness.service.trialSessions.last
        #expect(session?.windows.first?.endedEarly == true)
        #expect(session?.disconnectReason == "Disconnected by you: Stop")
        #expect(session?.isOpen == false)
    }

    @Test func linkDropDuringAStepDisablesWritesAndDoesNotResend() async {
        let harness = Harness(listeningWindow: .milliseconds(20), phoneStatusGap: .milliseconds(200))
        harness.connect()
        await sendAndWait(harness, .deviceName)
        harness.service.send(harness.service.plan(.phoneStatus, networkClass: .zero)!)
        #expect(await waitUntil { harness.transport.writes.count == 2 })
        let commandsBeforeDrop = harness.transport.commands.count
        harness.transport.send(.disconnected(bikeID, BikeTransportError(message: "CBErrorDomain 6: The connection has timed out unexpectedly.", isConnectionTimeout: true)))
        try? await Task.sleep(for: .milliseconds(600))

        #expect(harness.transport.writes.count == 2)
        #expect(harness.transport.commands.count == commandsBeforeDrop)
        #expect(!harness.service.isWriteTrialAvailable)
        #expect(BikeWriteStep.allCases.allSatisfy { !harness.service.canSend($0, networkClass: .three) })
        #expect(harness.service.failure?.contains("CBError 6, timed out (the bike went silent or ignition was turned off)") == true)
        #expect(harness.service.trialSessions.last?.disconnectReason == "Disconnected by the bike: CBError 6, timed out (the bike went silent or ignition was turned off)")
        #expect(throws: BikeWriteError.notConnected) { try harness.service.write(.phoneStatus(.standard)) }
    }

    @Test func aRejectedWriteStopsTheTrial() async {
        let harness = Harness(listeningWindow: .milliseconds(20), phoneStatusGap: .milliseconds(5))
        harness.connect()
        await sendAndWait(harness, .deviceName)
        harness.transport.writeError = .notReady
        harness.service.send(harness.service.plan(.phoneStatus, networkClass: .zero)!)
        #expect(await waitUntil { harness.service.sendingStep == nil })
        harness.transport.writeError = nil
        try? await Task.sleep(for: .milliseconds(50))

        #expect(harness.transport.writes.count == 1)
        #expect(harness.service.activeWindow == nil)
        #expect(harness.service.openSession?.haltReason == BikeWriteError.notReady.message)
        #expect(harness.service.openSession?.writes.last?.accepted == false)
        #expect(BikeWriteStep.allCases.allSatisfy { !harness.service.canSend($0, networkClass: .three) })
        #expect(harness.service.phase == .connected)
    }

    @Test func ownerObservationsAreKeptPerStep() async {
        let harness = Harness(listeningWindow: .milliseconds(20))
        harness.connect()
        await sendAndWait(harness, .deviceName)
        let id = harness.service.openSession!.id
        harness.service.setObservation(BikeTrialObservation(bluetoothIcon: .yes, telemetryStarted: .no), for: .deviceName, inSession: id)
        harness.service.disconnect()
        harness.service.setObservation(BikeTrialObservation(bluetoothIcon: .yes, telemetryStarted: .yes), for: .deviceName, inSession: id)
        #expect(harness.service.trialSessions.last?.observations[.deviceName] == BikeTrialObservation(bluetoothIcon: .yes, telemetryStarted: .yes))
        let cluster = BikeTrialObservation(connectionMessage: .yes, greeting: .no, batteryIndicator: .yes)
        harness.service.setObservation(cluster, for: .deviceName, inSession: id)
        #expect(harness.service.trialSessions.last?.observations[.deviceName]?.connectionMessage == .yes)
        #expect(harness.service.trialSessions.last?.observations[.deviceName]?.greeting == .no)
        #expect(harness.service.trialSessions.last?.observations[.deviceName]?.batteryIndicator == .yes)
    }
}

@MainActor
@Suite struct DisconnectNoteTests {
    @Test func unexpectedDisconnectNoteHasASingleFullStop() async {
        let harness = Harness()
        harness.connect()
        harness.transport.send(.disconnected(bikeID, BikeTransportError(message: "CBErrorDomain 7: The specified device has disconnected from us.", cbErrorCode: 7)))
        let entry = await harness.waitForTraffic { $0.note.hasPrefix("Disconnected by") }
        #expect(entry?.note == "Disconnected by the bike: CBError 7, the bike ended the connection. Not reconnecting.")
        #expect(harness.service.failure?.contains("..") == false)
    }

    @Test func timeoutIsDescribedAsIgnitionOff() async {
        let harness = Harness()
        harness.connect()
        harness.transport.send(.disconnected(bikeID, BikeTransportError(message: "CBErrorDomain 6: The connection has timed out unexpectedly.", isConnectionTimeout: true)))
        let entry = await harness.waitForTraffic { $0.note.hasPrefix("Disconnected by") }
        #expect(entry?.note == "Disconnected by the bike: CBError 6, timed out (the bike went silent or ignition was turned off). Not reconnecting.")
        #expect(entry?.note.contains("..") == false)
        #expect(BLEBikeService.withoutFinalPeriod("timed out unexpectedly..") == "timed out unexpectedly")
    }
}
