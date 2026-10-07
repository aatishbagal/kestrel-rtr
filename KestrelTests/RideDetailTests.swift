import CoreLocation
import Foundation
import SwiftData
import Testing
@testable import Kestrel

private let start = Date(timeIntervalSince1970: 1_790_000_000)

private func sample(at offset: TimeInterval, gear: Int?, speed: Double? = nil, rpm: Int? = nil) -> RideSample {
    RideSample(timestamp: start.addingTimeInterval(offset), bikeSpeed: speed, rpm: rpm, gear: gear)
}

@Suite struct SampleCompressionTests {
    private var fullSamples: [RideSample] {
        (0..<500).map { index in
            let offset = Double(index) * 0.1
            return RideSample(
                timestamp: start.addingTimeInterval(offset + 0.123_456),
                latitude: 18.520_412_345 + offset * 1e-5,
                longitude: 73.856_712_345 - offset * 1e-5,
                gpsSpeed: 42.123_456_789,
                course: 359.999,
                horizontalAccuracy: 4.7,
                altitude: -12.5,
                bikeSpeed: 41.9,
                rpm: 6_250 + index,
                gear: index % 6,
                leanAngle: -31.25,
                longitudinalG: -0.42,
                lateralG: 1.125,
                heartRate: 140
            )
        }
    }

    @Test func roundTripsEveryField() throws {
        let samples = fullSamples
        #expect(try RideSampleCodec.decompress(try RideSampleCodec.compress(samples)) == samples)
    }

    @Test func roundTripsSparseSamples() throws {
        let samples = [
            RideSample(timestamp: start),
            RideSample(timestamp: start.addingTimeInterval(1), latitude: 18.52, longitude: 73.85, gpsSpeed: 0, horizontalAccuracy: 5),
            RideSample(timestamp: start.addingTimeInterval(2), bikeSpeed: 12, rpm: 3200, gear: 1),
            RideSample(timestamp: start.addingTimeInterval(3), gear: 0, heartRate: 98),
            RideSample(timestamp: start.addingTimeInterval(4), leanAngle: 0, lateralG: 0),
        ]
        #expect(try RideSampleCodec.decompress(try RideSampleCodec.compress(samples)) == samples)
    }

    @Test func roundTripsAnEmptyRide() throws {
        #expect(try RideSampleCodec.decompress(try RideSampleCodec.compress([])) == [])
    }

    @Test func compressesWellBelowTheRawSize() throws {
        let samples = fullSamples
        let raw = try JSONEncoder().encode(samples)
        #expect(try RideSampleCodec.compress(samples).count < raw.count / 4)
    }

    @Test func readsRidesStoredInTheEarlierJSONFormat() throws {
        let samples = Array(fullSamples.prefix(20)) + [RideSample(timestamp: start.addingTimeInterval(60))]
        let legacy = try (JSONEncoder().encode(samples) as NSData).compressed(using: .lzfse) as Data
        #expect(try RideSampleCodec.decompress(legacy) == samples)
    }

    @Test func rejectsCorruptData() throws {
        let encoded = try RideSampleCodec.compress(fullSamples)
        #expect(throws: (any Error).self) {
            try RideSampleCodec.decompress(encoded.prefix(encoded.count / 2))
        }
        #expect(throws: (any Error).self) {
            try RideSampleCodec.decompress(Data("KRS1 not a stream".utf8))
        }
    }
}

@Suite struct GearShiftTests {
    @Test func detectsShiftsWithTheSpeedAndRPMBeforeEachChange() {
        let samples = [
            sample(at: 0, gear: 0, speed: 0, rpm: 1400),
            sample(at: 1, gear: 1, speed: 5, rpm: 3000),
            sample(at: 2, gear: 1, speed: 18, rpm: 6200),
            sample(at: 3, gear: 2, speed: 20, rpm: 4400),
            sample(at: 4, gear: 2, speed: 32, rpm: 6500),
            sample(at: 5, gear: 3, speed: 34, rpm: 4900),
            sample(at: 6, gear: 3, speed: 30, rpm: 4300),
            sample(at: 7, gear: 2, speed: 28, rpm: 5600),
        ]
        let shifts = GearShift.shifts(in: samples)

        #expect(shifts.map(\.fromGear) == [1, 2, 3])
        #expect(shifts.map(\.toGear) == [2, 3, 2])
        #expect(shifts.map(\.isUpshift) == [true, true, false])
        #expect(shifts.map(\.speed) == [18, 32, 30])
        #expect(shifts.map(\.rpm) == [6200, 6500, 4300])
        #expect(shifts.map(\.timestamp) == [3, 5, 7].map { start.addingTimeInterval($0) })
    }

    @Test func countsAShiftThroughNeutralButNotAStop() {
        let samples = [
            sample(at: 0, gear: 1, speed: 15, rpm: 5800),
            sample(at: 1, gear: 0, speed: 16, rpm: 3000),
            sample(at: 2, gear: 2, speed: 17, rpm: 4000),
            sample(at: 3, gear: 2, speed: 2, rpm: 1600),
            sample(at: 4, gear: 0, speed: 0, rpm: 1400),
            sample(at: 40, gear: 0, speed: 0, rpm: 1400),
            sample(at: 41, gear: 1, speed: 3, rpm: 2800),
        ]
        let shifts = GearShift.shifts(in: samples)

        #expect(shifts.count == 1)
        #expect(shifts.first?.fromGear == 1)
        #expect(shifts.first?.toGear == 2)
        #expect(shifts.first?.speed == 15)
    }

    @Test func startsOverWhenTheBikeDropsOut() {
        let samples = [
            sample(at: 0, gear: 2, speed: 25),
            sample(at: 1, gear: nil),
            sample(at: 2, gear: 3, speed: 35),
            sample(at: 3, gear: 3, speed: 36),
        ]
        #expect(GearShift.shifts(in: samples).isEmpty)
    }

    @Test func ignoresRidesWithoutGearData() {
        let samples = (0..<10).map { sample(at: Double($0), gear: nil, speed: 30) }
        #expect(GearShift.shifts(in: samples).isEmpty)
    }
}

@Suite struct GPXExporterTests {
    private final class TrackPointCounter: NSObject, XMLParserDelegate {
        var trackPoints = 0
        var elevations = 0
        var times = 0
        var root: String?
        var version: String?

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            if root == nil {
                root = elementName
                version = attributes["version"]
            }
            switch elementName {
            case "trkpt":
                if attributes["lat"].flatMap(Double.init) != nil, attributes["lon"].flatMap(Double.init) != nil {
                    trackPoints += 1
                }
            case "ele": elevations += 1
            case "time": times += 1
            default: break
            }
        }
    }

    private var samples: [RideSample] {
        (0..<120).map { index in
            let offset = Double(index)
            let hasFix = !index.isMultiple(of: 10)
            return RideSample(
                timestamp: start.addingTimeInterval(offset),
                latitude: hasFix ? 18.52 + offset * 1e-4 : nil,
                longitude: hasFix ? 73.85 + offset * 1e-4 : nil,
                altitude: index < 60 ? 560 + offset : nil
            )
        }
    }

    @Test func writesWellFormedGPXWithOnePointPerFix() throws {
        let document = GPXExporter.document(name: "Sortie · 8:50 AM <Sinhagad & back>", samples: samples)
        let parser = XMLParser(data: Data(document.utf8))
        let counter = TrackPointCounter()
        parser.delegate = counter

        #expect(parser.parse(), "\(parser.parserError?.localizedDescription ?? "")")
        #expect(counter.root == "gpx")
        #expect(counter.version == "1.1")
        #expect(counter.trackPoints == 108)
        #expect(counter.elevations == 54)
        #expect(counter.times == 108 + 1)
        #expect(document.contains("&lt;Sinhagad &amp; back&gt;"))
        #expect(document.contains("<time>2026-09-21T14:13:21Z</time>"))
    }

    @Test func writesAnEmptyTrackForRidesWithoutGPS() {
        let document = GPXExporter.document(name: "Ride", samples: [RideSample(timestamp: start)])
        let parser = XMLParser(data: Data(document.utf8))
        let counter = TrackPointCounter()
        parser.delegate = counter

        #expect(parser.parse())
        #expect(counter.trackPoints == 0)
    }

    @Test func writesAFileNamedAfterTheRide() throws {
        let url = try GPXExporter.write(name: "Sortie · 8:50 AM", rideID: UUID(), samples: samples)
        #expect(url.lastPathComponent == "Sortie · 8-50 AM.gpx")
        #expect(try String(contentsOf: url, encoding: .utf8) == GPXExporter.document(name: "Sortie · 8:50 AM", samples: samples))
    }
}

@Suite struct RideDetailContentTests {
    @Test func hidesLeanAndGForceWhenThePhoneWasNotMounted() {
        let ride = Ride(kind: .sortie, startDate: start, endDate: start, maxLean: 30, maxGForce: 1.2, phoneMounted: false)
        let titles = ride.statTiles.map(\.title)
        #expect(!titles.contains("Max lean"))
        #expect(!titles.contains("G-force"))
        #expect(titles.count == 7)
    }

    @Test func showsADashForUnknownValues() {
        let ride = Ride(kind: .auto, startDate: start, endDate: start, distance: 5100, duration: 857, phoneMounted: true)
        let values = Dictionary(uniqueKeysWithValues: ride.statTiles.map { ($0.title, $0.value) })
        #expect(values["Distance"] == "5.1")
        #expect(values["Duration"] == "14:17")
        for title in ["Top speed", "0–60", "Max RPM", "Max lean", "G-force", "Altitude", "Avg heart"] {
            #expect(values[title] == "—", "\(title)")
        }
        #expect(ride.statTiles.filter { $0.glow != nil }.map(\.title) == ["Top speed"])
    }

    @Test func offersOnlyTheChartsWithData() {
        let samples = [
            RideSample(timestamp: start, gpsSpeed: 10, leanAngle: 5),
            RideSample(timestamp: start.addingTimeInterval(1), gpsSpeed: 12, rpm: 4000, gear: 2, leanAngle: 7),
        ]
        #expect(RideChartSeries.available(in: samples, phoneMounted: false) == [.speed, .rpm, .gears])
        #expect(RideChartSeries.available(in: samples, phoneMounted: true) == [.speed, .rpm, .lean, .gears])
    }

    @Test func keepsThePeakWhenDownsampling() {
        let points = (0..<3600).map { index in
            RideChartPoint(id: index, date: start.addingTimeInterval(Double(index)), value: index == 1234 ? 99 : Double(index % 50), segment: 0)
        }
        let plotted = RideChartSeries.downsampled(points, to: RideChartSeries.maxPlottedPoints)
        #expect(plotted.count <= RideChartSeries.maxPlottedPoints)
        #expect(plotted.contains { $0.id == 1234 })
        #expect(plotted.map(\.id) == plotted.map(\.id).sorted())
    }

    @Test func mapsAScrubbedSampleToTheNearestFix() throws {
        let samples = (0..<10).map { index in
            RideSample(
                timestamp: start.addingTimeInterval(Double(index)),
                latitude: [2, 3, 7].contains(index) ? nil : Double(index),
                longitude: [2, 3, 7].contains(index) ? nil : 0,
                horizontalAccuracy: index == 5 ? 80 : 5
            )
        }
        let route = try #require(RideRoute(samples: samples))
        #expect(route.coordinates.map(\.latitude) == [0, 1, 4, 6, 8, 9])
        #expect(route.coordinate(nearestSample: 2).latitude == 1)
        #expect(route.coordinate(nearestSample: 3).latitude == 4)
        #expect(route.coordinate(nearestSample: 5).latitude == 6)
        #expect(route.coordinate(nearestSample: 7).latitude == 8)
        #expect(route.coordinate(nearestSample: 20).latitude == 9)
    }
}

@Suite struct RideDeletionTests {
    private func makeContext(rides count: Int) throws -> (ModelContext, [Ride]) {
        let context = ModelContext(try ModelContainer.kestrelInMemory())
        let rides = (0..<count).map { Ride(kind: .auto, startDate: start.addingTimeInterval(Double($0) * 3600), endDate: start) }
        rides.forEach(context.insert)
        try context.save()
        return (context, rides)
    }

    private func storedIDs(_ context: ModelContext) throws -> Set<UUID> {
        Set(try context.fetch(FetchDescriptor<Ride>()).map(\.id))
    }

    @Test func hidesARideAndDeletesItWhenTheUndoWindowEnds() throws {
        let (context, rides) = try makeContext(rides: 2)
        let deletion = RideDeletion(modelContext: context)
        deletion.delete(rides[0], at: start)

        #expect(rides.excludingPendingDeletion(deletion).map(\.id) == [rides[1].id])
        #expect(try storedIDs(context).count == 2)

        deletion.tick(at: start.addingTimeInterval(RideDeletion.undoWindow - 1))
        #expect(try storedIDs(context).count == 2)
        deletion.tick(at: start.addingTimeInterval(RideDeletion.undoWindow))
        #expect(deletion.pending == nil)
        #expect(try storedIDs(context) == [rides[1].id])
    }

    @Test func undoKeepsTheRide() throws {
        let (context, rides) = try makeContext(rides: 1)
        let deletion = RideDeletion(modelContext: context)
        deletion.delete(rides[0], at: start)
        deletion.undo()
        deletion.tick(at: start.addingTimeInterval(RideDeletion.undoWindow * 2))

        #expect(rides.excludingPendingDeletion(deletion).count == 1)
        #expect(try storedIDs(context) == [rides[0].id])
    }

    @Test func aSecondDeleteMakesTheFirstFinal() throws {
        let (context, rides) = try makeContext(rides: 3)
        let deletion = RideDeletion(modelContext: context)
        deletion.delete(rides[0], at: start)
        deletion.delete(rides[1], at: start.addingTimeInterval(2))
        deletion.undo()

        #expect(try storedIDs(context) == [rides[1].id, rides[2].id])
    }
}
