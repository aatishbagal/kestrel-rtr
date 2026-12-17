import Foundation
import Testing
import BikeProtocol
@testable import BikeKit

@MainActor
private func waitUntil(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<300 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

@MainActor
private extension Harness {
    var cancels: Int {
        transport.commands.filter { $0 == .cancelConnection(bikeID) }.count
    }
}

@Suite struct BikeDisconnectCauseWordingTests {
    @Test func everyCauseSaysWhoEndedTheLink() {
        let cases: [(BikeDisconnectCause, String)] = [
            (.disconnectButton, "Disconnected by you: Disconnect button"),
            (.writeTrialStop, "Disconnected by you: Stop"),
            (.sourceSwitched(to: .mock), "Disconnected: source switched to Mock"),
            (.linkLost(BikeTransportError(message: "x", isConnectionTimeout: true, cbErrorCode: 6)), "Disconnected by the bike: CBError 6, timed out (the bike went silent or ignition was turned off)"),
            (.linkLost(BikeTransportError(message: "x", cbErrorCode: 7)), "Disconnected by the bike: CBError 7, the bike ended the connection"),
            (.linkLost(BikeTransportError(message: "x", cbErrorCode: 10)), "Disconnected by iOS: CBError 10, the connection failed"),
            (.linkLost(BikeTransportError(message: "Link lost.")), "Disconnected by iOS: Link lost"),
            (.linkLost(nil), "Disconnected by the bike or iOS: no reason given"),
            (.bluetoothUnavailable(.poweredOff), "Disconnected by iOS: Bluetooth turned off"),
            (.bluetoothUnavailable(.unauthorized), "Disconnected by iOS: Bluetooth not allowed"),
            (.setupFailed("Connection timed out after 15 sec"), "Disconnected by Kestrel: Connection timed out after 15 sec"),
            (.connectFailed("Could not connect: refused."), "Disconnected by iOS: Could not connect: refused"),
        ]
        for (cause, note) in cases {
            #expect(cause.note == note)
            #expect(!cause.note.contains(".."))
        }
        #expect(BikeDisconnectCause.disconnectButton.endedByOwner)
        #expect(BikeDisconnectCause.writeTrialStop.endedByOwner)
        #expect(!BikeDisconnectCause.sourceSwitched(to: .mock).endedByOwner)
        #expect(!BikeDisconnectCause.linkLost(nil).endedByOwner)
    }

    @Test func aTimeoutWithoutACodeStillReadsAsIgnitionOff() {
        let cause = BikeDisconnectCause.linkLost(BikeTransportError(message: "CBErrorDomain 6: The connection has timed out unexpectedly.", isConnectionTimeout: true))
        #expect(cause.note == "Disconnected by the bike: CBError 6, timed out (the bike went silent or ignition was turned off)")
        #expect(cause.detail == "CBError 6, timed out (the bike went silent or ignition was turned off)")
    }
}

@MainActor
@Suite struct BikeDisconnectCauseTests {
    @Test func lifecycleEventsNeverEndTheConnection() async {
        let harness = Harness()
        harness.connect()
        for note in ["Developer screen appeared", "Developer screen disappeared", "Developer screen appeared", "App inactive", "App background", "App active", "Developer screen disappeared"] {
            harness.service.logLifecycle(note)
        }
        harness.transport.send(.radioStateChanged(.poweredOn))
        #expect(await harness.waitForTraffic { $0.note == "Lifecycle: Developer screen disappeared" } != nil)
        #expect(harness.cancels == 0)
        #expect(harness.service.phase == .connected)
        #expect(harness.service.openSession != nil)
        #expect(harness.service.lastDisconnectCause == nil)
        #expect(harness.service.isWriteTrialAvailable)
    }

    @Test func lifecycleNotesAreLoggedOnlyForTheRealSource() async {
        let harness = Harness()
        harness.service.stop()
        harness.service.logLifecycle("Developer screen appeared")
        try? await Task.sleep(for: .milliseconds(50))
        #expect(!harness.traffic.contains { $0.note.hasPrefix("Lifecycle") })
    }

    @Test func disconnectButtonCancelsOnceAndRecordsItsCause() async {
        let harness = Harness()
        harness.connect()
        harness.service.disconnect()
        #expect(harness.cancels == 1)
        #expect(harness.service.lastDisconnectCause == .disconnectButton)
        #expect(harness.service.trialSessions.last?.disconnectReason == "Disconnected by you: Disconnect button")
        #expect(await harness.waitForTraffic { $0.note == "Disconnected by you: Disconnect button" } != nil)
        harness.service.disconnect()
        #expect(harness.cancels == 1)
    }

    @Test func stopRecordsTheStopCause() async {
        let harness = Harness()
        harness.connect()
        harness.service.stopWriteTrial()
        #expect(harness.cancels == 1)
        #expect(harness.service.lastDisconnectCause == .writeTrialStop)
        #expect(await harness.waitForTraffic { $0.note == "Disconnected by you: Stop" } != nil)
    }

    @Test(arguments: [
        (6, "Disconnected by the bike: CBError 6, timed out (the bike went silent or ignition was turned off)"),
        (7, "Disconnected by the bike: CBError 7, the bike ended the connection"),
    ])
    func aBikeDropIsLoggedWithItsCodeAndNotCancelled(code: Int, note: String) async {
        let harness = Harness()
        harness.connect()
        let error = BikeTransportError(message: "CBErrorDomain \(code): from iOS.", isConnectionTimeout: code == 6, cbErrorCode: code)
        harness.transport.send(.disconnected(bikeID, error))
        #expect(harness.cancels == 0)
        #expect(harness.service.phase == .idle)
        #expect(harness.service.lastDisconnectCause == .linkLost(error))
        #expect(harness.service.trialSessions.last?.disconnectReason == note)
        #expect(await harness.waitForTraffic { $0.note == "\(note). Not reconnecting." } != nil)
        #expect(harness.transport.commands.last != .connect(bikeID))
    }

    @Test func bluetoothOffEndsTheConnectionWithoutCancelling() async {
        let harness = Harness()
        harness.connect()
        harness.transport.send(.radioStateChanged(.poweredOff))
        #expect(harness.cancels == 0)
        #expect(harness.service.lastDisconnectCause == .bluetoothUnavailable(.poweredOff))
        #expect(harness.service.trialSessions.last?.disconnectReason == "Disconnected by iOS: Bluetooth turned off")
        #expect(await harness.waitForTraffic { $0.note == "Bluetooth: Off" } != nil)
    }

    @Test func switchingToMockDisconnectsWithTheSourceSwitchedCause() async {
        let harness = Harness()
        harness.service.stop()
        let selector = BikeServiceSelector(mock: MockBikeService(status: .disconnected), real: harness.service, source: .real)
        let stream = selector.trafficUpdates()
        let collector = Task {
            var notes: [String] = []
            for await entry in stream {
                notes.append(entry.note)
                if entry.note.hasPrefix("Source switched") { break }
            }
            return notes
        }
        selector.start()
        harness.connect()
        selector.select(.mock)
        let notes = await collector.value
        #expect(harness.cancels == 1)
        #expect(harness.service.lastDisconnectCause == .sourceSwitched(to: .mock))
        #expect(harness.service.trialSessions.last?.disconnectReason == "Disconnected: source switched to Mock")
        #expect(notes.suffix(2) == ["Disconnected: source switched to Mock", "Source switched to Mock"])
        selector.stop()
    }

    @Test func aConnectTimeoutIsASetupFailure() async {
        let harness = Harness(connectTimeout: .milliseconds(20))
        harness.connectToNotify()
        #expect(await waitUntil { harness.service.phase == .idle })
        #expect(harness.cancels == 1)
        let entry = await harness.waitForTraffic { $0.note.hasPrefix("Disconnected by Kestrel") }
        #expect(entry?.note.hasPrefix("Disconnected by Kestrel: Connection timed out after") == true)
        #expect(entry?.note.hasSuffix(". Not retrying.") == true)
        #expect(entry?.note.contains("..") == false)
    }

    // Everything the owner and the bike can do short of an explicit cause leaves the link alone.
    @Test func onlyTheExplicitCausesCancelTheLink() async {
        let harness = Harness(listeningWindow: .milliseconds(20), phoneStatusGap: .milliseconds(5))
        harness.connect()
        let service = harness.service
        service.logLifecycle("Developer screen disappeared")
        service.scan()
        service.stopScan()
        service.reconnect()
        service.connect(to: BikeAdvertisement(id: bikeID, name: "TVS1", rssi: -40))
        service.readInfo()
        for _ in 0..<4 {
            harness.transport.send(.valueUpdated(bikeID, BikeCharacteristicID(service: BLEBikeService.deviceInformationService, characteristic: "2A24"), .success([0x31])))
        }
        harness.notify([0x41, 0x2A, 0x00])
        harness.transport.send(.valueUpdated(bikeID, notifyID, .failure(BikeTransportError(message: "notify error"))))
        harness.transport.send(.radioStateChanged(.poweredOn))
        harness.transport.send(.discovered(BikeAdvertisement(id: UUID(), name: "TVS9", rssi: -70)))
        harness.transport.send(.disconnected(UUID(), BikeTransportError(message: "another device", cbErrorCode: 7)))
        for step in BikeWriteStep.allCases {
            guard let plan = service.plan(step, networkClass: .zero) else { continue }
            service.send(plan)
            _ = await waitUntil { service.sendingStep == nil && service.activeWindow == nil }
            if let session = service.openSession {
                service.setObservation(BikeTrialObservation(bluetoothIcon: .yes), for: step, inSession: session.id)
            }
        }
        harness.transport.writeError = .notReady
        _ = try? service.write(.deviceName)
        harness.transport.writeError = nil
        #expect(service.openSession?.haltReason != nil)

        #expect(harness.cancels == 0)
        #expect(service.phase == .connected)
        #expect(service.lastDisconnectCause == nil)

        service.disconnect()
        #expect(harness.cancels == 1)
    }
}
