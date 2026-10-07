import BikeKit
import BikeProtocol
import CoreTransferable
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import Kestrel

@Suite struct ClusterTestStepTests {
    @Test func arrowSweepCoversEveryPictogramIDInOrder() {
        let steps = ClusterTest.arrowSweep.steps()
        #expect(steps.count == 256)
        let ids = steps.compactMap { $0.packets.first.flatMap(NavigationMessage.init)?.pictogramID }
        #expect(ids == (0...255).map(UInt8.init))
    }

    @Test func networkSweepChangesOnlyByteElevenAndKeepsValidChecksums() throws {
        let steps = ClusterTest.networkSweep.steps()
        #expect(steps.count == 256)
        let first = try #require(steps.first?.packets.first)
        for (index, step) in steps.enumerated() {
            let packet = try #require(step.packets.first)
            #expect(packet.dataID == DataID.phoneStatus)
            #expect(packet[PhoneStatusMessage.networkTypeByte] == UInt8(index))
            #expect(try Packet(bytes: packet.bytes) == packet)
            for byte in Packet.payloadRange where byte != PhoneStatusMessage.networkTypeByte {
                #expect(packet[byte] == first[byte])
            }
        }
    }

    @Test func textLimitsGrowEachSampleToSeventeenCharacters() throws {
        let steps = ClusterTest.textLimits.steps()
        #expect(steps.count == ClusterTest.textSamples.count * TextRowMessage.characterLimit)
        for (sampleIndex, sample) in ClusterTest.textSamples.enumerated() {
            for length in 1...TextRowMessage.characterLimit {
                let step = steps[sampleIndex * TextRowMessage.characterLimit + length - 1]
                let expected = String(sample.text.prefix(length))
                #expect(expected.count == length)
                let parts = try step.packets.map { try #require(TextRowMessage.Part($0)) }
                #expect(String(decoding: parts.flatMap(\.bytes), as: UTF8.self) == expected)
            }
        }
    }
}

@Suite struct PacketCaptureTests {
    @Test func telemetryOverrideDrivesTheMockBike() {
        let bike = MockBikeService(status: .disconnected)
        bike.resumeSimulation()
        let capture = PacketCapture(bikeService: bike)

        capture.overrideBike(with: TelemetryMessage(speedKmh: 88, rpm: 7_200, gear: 4))
        #expect(bike.isOverridden)
        #expect(capture.isOverridingBike)
        #expect(bike.status == BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 88, rpm: 7_200, gear: .engaged(4))))
        #expect(capture.bikeStatus == bike.status)

        capture.overrideBike(with: TelemetryMessage(speedKmh: 0, rpm: 1_400, gear: TelemetryMessage.neutral))
        #expect(bike.status.telemetry?.gear == .neutral)

        capture.resumeSimulation()
        #expect(!bike.isOverridden)
        #expect(!capture.isOverridingBike)
        #expect(capture.entries.contains { $0.direction == .event && $0.note.contains("connected") })
    }

    @Test func sendingLogsEveryPacketAsSent() {
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        let packets = TextRowMessage(text: "abcdefghijklmnopq").packets
        capture.send(packets, note: "Manual")
        #expect(capture.entries.map(\.direction) == [.sent, .sent])
        #expect(capture.entries.compactMap(\.packet) == packets)
    }

    @Test func clusterTestLogsEveryStepThenFinishes() async throws {
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        capture.run(.arrowSweep, hold: .zero)
        for _ in 0..<1_000 where capture.isTestRunning {
            try await Task.sleep(for: .milliseconds(10))
        }
        let run = try #require(capture.testRun)
        #expect(run.isFinished)
        let sent = capture.entries.filter { $0.direction == .sent }.compactMap(\.packet)
        #expect(sent.count == 256)
        #expect(sent.compactMap { NavigationMessage($0)?.pictogramID } == (0...255).map(UInt8.init))
    }

    @Test func stoppingATestEndsItEarly() {
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        capture.run(.networkSweep, hold: .seconds(60))
        #expect(capture.isTestRunning)
        capture.stopTest()
        #expect(!capture.isTestRunning)
        #expect(capture.testRun == nil)
    }
}

@Suite struct CaptureExportTests {
    @Test func writesEveryEntryAsJSON() throws {
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        let packet = TelemetryMessage(speedKmh: 42, rpm: 4_000, gear: 2).packet
        capture.send([packet], note: "Manual")
        capture.overrideBike(with: TelemetryMessage(speedKmh: 42, rpm: 4_000, gear: 2))

        let export = CaptureExport(entries: capture.entries)
        let url = try export.write()
        #expect(url.pathExtension == "json")
        let document = try CaptureExport.decoder.decode(CaptureExport.Document.self, from: Data(contentsOf: url))

        #expect(document.synthetic)
        #expect(document.entries.count == capture.entries.count)
        #expect(document.entries.first?.direction == .sent)
        #expect(try Packet(hex: try #require(document.entries.first?.hex)) == packet)
        #expect(document.entries.contains { $0.direction == .event && $0.hex == nil })
        for (written, entry) in zip(document.entries, capture.entries) {
            #expect(abs(written.timestamp.timeIntervalSince(entry.date)) < 0.001)
        }
    }

    @Test func transferRepresentationExportsTheSameJSON() async throws {
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        capture.send([NavigationMessage(pictogramID: 7).packet], note: "Manual")
        let export = CaptureExport(entries: capture.entries)
        let data = try await export.exported(as: .json)
        #expect(data == (try export.data()))
    }
}
