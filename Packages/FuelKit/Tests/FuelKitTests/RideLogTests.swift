import Foundation
import Testing
@testable import FuelKit

// Fake data only: invented positions over open ocean and made-up dates.
private let start = Date(timeIntervalSince1970: 1_893_499_200) // 2030-01-01 12:00:00 UTC
private let utc = TimeZone(secondsFromGMT: 0) ?? .gmt

private func sample(
    _ offset: TimeInterval,
    located: Bool = true,
    bike: Bool = true,
    heartRate: Int? = nil
) -> RideLogSample {
    RideLogSample(
        timestamp: start.addingTimeInterval(offset),
        latitude: located ? 0.5 + offset * 0.0001 : nil,
        longitude: located ? -30.25 - offset * 0.0001 : nil,
        gpsSpeed: located ? 40 : nil,
        bikeSpeed: bike ? 42 : nil,
        course: located ? 90 : nil,
        horizontalAccuracy: located ? 5 : nil,
        rpm: bike ? 6000 : nil,
        gear: bike ? 3 : nil,
        heartRate: heartRate
    )
}

private func ride(
    name: String = "Test loop",
    samples: [RideLogSample],
    modes: [RideLogModeChange] = []
) -> RideLogRide {
    RideLogRide(
        name: name,
        kind: "sortie",
        startDate: start,
        endDate: start.addingTimeInterval(600),
        distanceMetres: 5000,
        movingTime: 540,
        averageSpeed: 33.3333,
        topSpeed: 80,
        maxRPM: 9000,
        modeChanges: modes,
        samples: samples
    )
}

// Splits an RFC 4180 document into records of fields.
private func parseCSV(_ text: String) -> [[String]] {
    var records: [[String]] = []
    var record: [String] = []
    var field = ""
    var inQuotes = false
    var characters = Array(text)[...]
    while let character = characters.popFirst() {
        if inQuotes {
            if character == "\"" {
                if characters.first == "\"" {
                    field.append("\"")
                    characters.removeFirst()
                } else {
                    inQuotes = false
                }
            } else {
                field.append(character)
            }
        } else if character == "\"" {
            inQuotes = true
        } else if character == "," {
            record.append(field)
            field = ""
        } else if character == "\r\n" || character == "\n" {
            record.append(field)
            records.append(record)
            record = []
            field = ""
        } else {
            field.append(character)
        }
    }
    return records
}

private func parseJSON(_ text: String) throws -> [String: Any] {
    let object = try JSONSerialization.jsonObject(with: Data(text.utf8))
    return try #require(object as? [String: Any])
}

@Suite struct RideLogNumberTests {
    @Test func roundsAndDropsTrailingZeros() {
        #expect(RideLogText.decimal(12.5, places: 2) == "12.5")
        #expect(RideLogText.decimal(12.0, places: 2) == "12")
        #expect(RideLogText.decimal(0.123_456_78, places: 7) == "0.1234568")
        #expect(RideLogText.decimal(-30.25, places: 7) == "-30.25")
        #expect(RideLogText.decimal(-0.000_000_01, places: 7) == "0")
        #expect(RideLogText.decimal(0.05, places: 1) == "0.1")
        #expect(RideLogText.decimal(1_234_567.25, places: 1) == "1234567.3")
        #expect(RideLogText.decimal(.nan, places: 2) == nil)
        #expect(RideLogText.decimal(.infinity, places: 2) == nil)
    }

    @Test func usesDotsWhereTheLocaleUsesCommas() {
        let localized = 12.5.formatted(.number.locale(Locale(identifier: "de_DE")))
        #expect(localized == "12,5")
        #expect(RideLogText.decimal(12.5, places: 2) == "12.5")
        let csv = RideLogCSV.document(ride(samples: [sample(0)]))
        #expect(csv.contains(",42,") && !csv.contains("42,0"))
    }

    @Test func writesUTCTimestampsWithMilliseconds() {
        #expect(RideLogText.timestamp(start.addingTimeInterval(1.25)) == "2030-01-01T12:00:01.250Z")
    }
}

@Suite struct RideLogCSVTests {
    @Test func writesTheHeaderInTheDocumentedOrder() {
        let records = parseCSV(RideLogCSV.document(ride(samples: [])))
        #expect(records == [[
            "time_utc", "elapsed_s", "latitude", "longitude", "altitude_m", "speed_kmh", "gps_speed_kmh",
            "bike_speed_kmh", "rpm", "gear", "riding_mode", "riding_mode_code", "heart_rate_bpm", "course_deg",
            "gps_accuracy_m", "lean_deg", "longitudinal_g", "lateral_g",
        ]])
    }

    @Test func writesOneRowPerSampleWithCRLF() {
        let document = RideLogCSV.document(ride(samples: [sample(0)]))
        #expect(document == """
        time_utc,elapsed_s,latitude,longitude,altitude_m,speed_kmh,gps_speed_kmh,bike_speed_kmh,rpm,gear,riding_mode,\
        riding_mode_code,heart_rate_bpm,course_deg,gps_accuracy_m,lean_deg,longitudinal_g,lateral_g\r
        2030-01-01T12:00:00.000Z,0,0.5,-30.25,,42,40,42,6000,3,,,,90,5,,,\r

        """)
    }

    @Test func leavesCellsEmptyForARideRecordedWithoutTheBike() throws {
        let records = parseCSV(RideLogCSV.document(ride(samples: [sample(0, bike: false)])))
        let row = try #require(records.last)
        let keys = RideLogColumns.keys
        #expect(row.count == keys.count)
        #expect(row[keys.firstIndex(of: "rpm") ?? 0] == "")
        #expect(row[keys.firstIndex(of: "gear") ?? 0] == "")
        #expect(row[keys.firstIndex(of: "bike_speed_kmh") ?? 0] == "")
        #expect(row[keys.firstIndex(of: "speed_kmh") ?? 0] == "40")
        #expect(row[keys.firstIndex(of: "heart_rate_bpm") ?? 0] == "")
    }

    @Test func keepsSamplesWithoutALocation() throws {
        let records = parseCSV(RideLogCSV.document(ride(samples: [sample(0), sample(1, located: false)])))
        #expect(records.count == 3)
        let row = try #require(records.last)
        #expect(row[2] == "" && row[3] == "")
        #expect(row[8] == "6000")
    }

    @Test func sortsSamplesByTimeAndCountsFromTheFirst() {
        let records = parseCSV(RideLogCSV.document(ride(samples: [sample(2), sample(0), sample(1.5)])))
        #expect(records.dropFirst().map { $0[1] } == ["0", "1.5", "2"])
    }

    @Test func fillsTheRidingModeInForceAtEachSample() {
        let modes = [
            RideLogModeChange(date: start.addingTimeInterval(2), code: 2, label: "Sport"),
            RideLogModeChange(date: start.addingTimeInterval(-5), code: 3, label: "Rain"),
            RideLogModeChange(date: start.addingTimeInterval(3), code: 0x7F, label: nil),
        ]
        let records = parseCSV(RideLogCSV.document(ride(samples: (0..<5).map { sample(Double($0)) }, modes: modes)))
        #expect(records.dropFirst().map { $0[10] } == ["Rain", "Rain", "Sport", "", ""])
        #expect(records.dropFirst().map { $0[11] } == ["3", "3", "2", "127", "127"])
    }

    @Test func leavesTheModeEmptyBeforeTheFirstReport() {
        let modes = [RideLogModeChange(date: start.addingTimeInterval(1), code: 1, label: "Urban")]
        let records = parseCSV(RideLogCSV.document(ride(samples: [sample(0), sample(1)], modes: modes)))
        #expect(records.dropFirst().map { $0[10] } == ["", "Urban"])
    }

    @Test func quotesTextThatNeedsIt() {
        #expect(RideLogCSV.field("Track, \"fast\"\nday") == "\"Track, \"\"fast\"\"\nday\"")
        #expect(RideLogCSV.field("Plain") == "Plain")
        let modes = [RideLogModeChange(date: start, code: 9, label: "Odd, \"mode\"")]
        let records = parseCSV(RideLogCSV.document(ride(samples: [sample(0)], modes: modes)))
        #expect(records.last?[10] == "Odd, \"mode\"")
    }

    @Test func keepsTimestampsContinuousAcrossADaylightSavingChange() throws {
        // 31 March 2030, 00:59:59 to 01:00:01 UTC, when central Europe moves its clocks forward.
        let change = Date(timeIntervalSince1970: 1_901_149_200)
        let samples = (-1...1).map { RideLogSample(timestamp: change.addingTimeInterval(Double($0)), rpm: 5000) }
        let ride = RideLogRide(name: "Night run", kind: "auto", startDate: change, endDate: change, samples: samples)
        let records = parseCSV(RideLogCSV.document(ride))
        #expect(records.dropFirst().map { $0[0] } == [
            "2030-03-31T00:59:59.000Z", "2030-03-31T01:00:00.000Z", "2030-03-31T01:00:01.000Z",
        ])
        #expect(records.dropFirst().map { $0[1] } == ["0", "1", "2"])
    }

    @Test func handlesAVeryLongRide() {
        // Ten hours at one sample a second.
        let samples = (0..<36_000).map { sample(Double($0), heartRate: 120) }
        let document = RideLogCSV.document(ride(samples: samples))
        let lines = document.split(separator: "\r\n", omittingEmptySubsequences: true)
        #expect(lines.count == 36_001)
        #expect(lines.last?.hasPrefix("2030-01-01T21:59:59.000Z,35999,") == true)
    }
}

@Suite struct RideLogJSONTests {
    @Test func parsesBackWithTheSummaryAndSamples() throws {
        let modes = [RideLogModeChange(date: start, code: 2, label: "Sport")]
        let samples = [sample(0, heartRate: 110), sample(1, located: false), sample(2, heartRate: 130)]
        let json = try parseJSON(RideLogJSON.document(ride(name: "Loop / \"one\"", samples: samples, modes: modes), appVersion: "1.2.0 (3)"))

        #expect(json["format"] as? String == "kestrel-ride-log")
        #expect(json["schema_version"] as? Int == 1)
        #expect(json["app_version"] as? String == "1.2.0 (3)")

        let summary = try #require(json["ride"] as? [String: Any])
        #expect(summary["name"] as? String == "Loop / \"one\"")
        #expect(summary["kind"] as? String == "sortie")
        #expect(summary["start_utc"] as? String == "2030-01-01T12:00:00.000Z")
        #expect(summary["end_utc"] as? String == "2030-01-01T12:10:00.000Z")
        #expect(summary["elapsed_s"] as? Double == 600)
        #expect(summary["moving_time_s"] as? Double == 540)
        #expect(summary["distance_m"] as? Double == 5000)
        #expect(summary["average_speed_kmh"] as? Double == 33.33)
        #expect(summary["top_speed_kmh"] as? Double == 80)
        #expect(summary["max_rpm"] as? Int == 9000)
        #expect(summary["best_0_to_60_s"] is NSNull)
        #expect(summary["phone_mounted"] as? Bool == false)
        #expect(summary["sample_count"] as? Int == 3)

        let changes = try #require(json["mode_changes"] as? [[String: Any]])
        #expect(changes.count == 1)
        #expect(changes.first?["mode"] as? String == "Sport")
        #expect(changes.first?["mode_code"] as? Int == 2)

        let table = try #require(json["samples"] as? [String: Any])
        #expect(table["columns"] as? [String] == RideLogColumns.keys)
        let rows = try #require(table["rows"] as? [[Any]])
        #expect(rows.count == 3)
        #expect(rows.allSatisfy { $0.count == RideLogColumns.keys.count })
        #expect(rows[0][0] as? String == "2030-01-01T12:00:00.000Z")
        #expect(rows[0][2] as? Double == 0.5)
        #expect(rows[0][10] as? String == "Sport")
        #expect(rows[1][2] is NSNull)
        #expect(rows[1][12] is NSNull)

        let heart = try #require(json["heart_rate"] as? [String: Any])
        #expect(heart["average_bpm"] as? Double == 120)
        #expect(heart["min_bpm"] as? Int == 110)
        #expect(heart["max_bpm"] as? Int == 130)
        #expect(heart["sample_count"] as? Int == 2)
        #expect((heart["rows"] as? [[Any]])?.count == 2)
    }

    @Test func omitsHeartRateWhenNoneWasRecorded() throws {
        let json = try parseJSON(RideLogJSON.document(ride(samples: [sample(0)]), appVersion: "1"))
        #expect(json["heart_rate"] == nil)
    }

    @Test func writesARideWithNoSamples() throws {
        let json = try parseJSON(RideLogJSON.document(ride(samples: []), appVersion: "1"))
        let table = try #require(json["samples"] as? [String: Any])
        #expect((table["rows"] as? [Any])?.isEmpty == true)
        #expect((json["mode_changes"] as? [Any])?.isEmpty == true)
        #expect((json["ride"] as? [String: Any])?["sample_count"] as? Int == 0)
    }

    @Test func keepsKeysInAStableOrder() {
        let document = RideLogJSON.document(ride(samples: [sample(0)]), appVersion: "1")
        let order = ["\"format\"", "\"schema_version\"", "\"app_version\"", "\"ride\"", "\"mode_changes\"", "\"samples\""]
        let positions = order.compactMap { document.range(of: $0)?.lowerBound }
        #expect(positions.count == order.count)
        #expect(positions == positions.sorted())
        #expect(document == RideLogJSON.document(ride(samples: [sample(0)]), appVersion: "1"))
    }

    @Test func escapesNamesWithAnyCharacters() throws {
        let name = "Ghat run, \"night\"\n\\ \u{01} छोटा 山道"
        let json = try parseJSON(RideLogJSON.document(ride(name: name, samples: [sample(0)]), appVersion: "1"))
        #expect((json["ride"] as? [String: Any])?["name"] as? String == name)
    }

    @Test func containsNothingAboutTheBikeOrRider() {
        let document = RideLogJSON.document(ride(samples: [sample(0)]), appVersion: "1")
        for word in ["peripheral", "serial", "rider", "uuid", "identifier", "account", "bluetooth"] {
            #expect(!document.lowercased().contains(word), "\(word)")
        }
    }
}

@Suite struct RideLogGPXTests {
    @Test func matchesTheEarlierGPXExportExactly() {
        let samples = [
            RideLogSample(timestamp: start, latitude: 0.5, longitude: -30.25, altitude: 12.34, bikeSpeed: 40, rpm: 5000),
            RideLogSample(timestamp: start.addingTimeInterval(1.25), rpm: 5100),
            RideLogSample(timestamp: start.addingTimeInterval(2), latitude: 0.5001, longitude: -30.2501),
        ]
        // Captured from GPXExporter before the formatter moved into this package.
        let expected = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Kestrel" xmlns="http://www.topografix.com/GPX/1/1" \
        xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" \
        xsi:schemaLocation="http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd">
          <metadata>
            <name>Test &lt;loop&gt; &amp; &quot;back&quot;</name>
            <time>2030-01-01T12:00:00Z</time>
          </metadata>
          <trk>
            <name>Test &lt;loop&gt; &amp; &quot;back&quot;</name>
            <trkseg>
              <trkpt lat="0.5000000" lon="-30.2500000">
                <ele>12.3</ele>
                <time>2030-01-01T12:00:00Z</time>
              </trkpt>
              <trkpt lat="0.5001000" lon="-30.2501000">
                <time>2030-01-01T12:00:02Z</time>
              </trkpt>
            </trkseg>
          </trk>
        </gpx>

        """
        #expect(RideLogGPX.document(name: "Test <loop> & \"back\"", samples: samples) == expected)
    }

    @Test func reportsWhetherThereIsATrack() {
        #expect(RideLogGPX.hasTrack([sample(0)]))
        #expect(!RideLogGPX.hasTrack([sample(0, located: false)]))
        #expect(!RideLogGPX.hasTrack([]))
    }
}

@Suite struct RideLogFileNameTests {
    @Test func replacesCharactersFileSystemsReject() {
        #expect(RideLogFileName.sanitized("Ride · 8:50 AM") == "Ride · 8-50 AM")
        #expect(RideLogFileName.sanitized("a/b\\c, \"d\"\ne") == "a-b-c, -d--e")
        #expect(RideLogFileName.sanitized("山道 run") == "山道 run")
        #expect(RideLogFileName.sanitized("..hidden") == "hidden")
    }

    @Test func fallsBackToTheDate() {
        #expect(RideLogFileName.base(name: "  ", startDate: start, timeZone: utc) == "2030-01-01 12.00")
        #expect(RideLogFileName.base(name: "...", startDate: start, timeZone: utc) == "2030-01-01 12.00")
        #expect(RideLogFileName.base(name: "Loop", startDate: start, timeZone: utc) == "Loop")
    }

    @Test func limitsLongNames() {
        let name = String(repeating: "x", count: 200)
        #expect(RideLogFileName.sanitized(name)?.count == RideLogFileName.maximumLength)
    }

    @Test func prefixesArchiveNamesWithTheDateAndKeepsThemUnique() {
        var used: Set<String> = []
        let base = RideLogFileName.archiveBase(name: "Loop", startDate: start, timeZone: utc)
        #expect(base == "2030-01-01 12.00 Loop")
        #expect(RideLogArchive.uniqueName(base, in: &used) == "2030-01-01 12.00 Loop")
        #expect(RideLogArchive.uniqueName(base, in: &used) == "2030-01-01 12.00 Loop 2")
        #expect(RideLogArchive.uniqueName(base.uppercased(), in: &used) == "2030-01-01 12.00 LOOP 3")
    }
}

@Suite struct RideLogArchiveTests {
    private func directory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "RideLogTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    private func fakeRides() -> [RideLogRide] {
        [
            ride(name: "Loop", samples: (0..<120).map { sample(Double($0)) }),
            ride(name: "Loop", samples: [sample(0, located: false, bike: true)]),
            RideLogRide(name: "", kind: "auto", startDate: start.addingTimeInterval(86_400), endDate: start.addingTimeInterval(86_460)),
        ]
    }

    @Test func zipsEveryRideWithAReadme() async throws {
        let directory = directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let rides = fakeRides()
        let updates = ProgressRecorder()

        let zip = try await RideLogArchive.build(
            rideCount: rides.count,
            folderName: "Kestrel rides",
            in: directory,
            appVersion: "1.0.0 (1)",
            timeZone: utc,
            loadRide: { rides[$0] },
            progress: { updates.append($0) }
        )

        #expect(zip.lastPathComponent == "Kestrel rides.zip")
        let data = try Data(contentsOf: zip)
        #expect(data.starts(with: [0x50, 0x4B, 0x03, 0x04]))
        #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "Kestrel rides").path(percentEncoded: false)))
        let names = zipEntryNames(data)
        #expect(names.contains("Kestrel rides/README.txt"))
        #expect(names.contains("Kestrel rides/2030-01-01 12.00 Loop.csv"))
        #expect(names.contains("Kestrel rides/2030-01-01 12.00 Loop.json"))
        #expect(names.contains("Kestrel rides/2030-01-01 12.00 Loop.gpx"))
        #expect(names.contains("Kestrel rides/2030-01-01 12.00 Loop 2.csv"))
        #expect(!names.contains("Kestrel rides/2030-01-01 12.00 Loop 2.gpx"))
        #expect(names.contains("Kestrel rides/2030-01-02 12.00.json"))
        #expect(updates.values.last == RideLogArchive.Progress(completed: 3, total: 3))
        #expect(updates.values.first == RideLogArchive.Progress(completed: 0, total: 3))
    }

    @Test func refusesAnEmptyRideList() async {
        await #expect(throws: RideLogArchive.ArchiveError.noRides) {
            _ = try await RideLogArchive.build(rideCount: 0, folderName: "Empty", in: directory(), appVersion: "1", loadRide: { _ in nil })
        }
    }

    @Test func leavesNothingBehindWhenCancelled() async throws {
        let directory = directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let task = Task {
            try await RideLogArchive.build(rideCount: 50, folderName: "Cancelled", in: directory, appVersion: "1", loadRide: { index in
                if index == 2 {
                    withUnsafeCurrentTask { $0?.cancel() }
                }
                return ride(samples: [sample(0)])
            })
        }
        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
        #expect(contents.isEmpty)
    }

    @Test func describesTheColumnsWithoutPersonalData() {
        let readme = RideLogArchive.readme(appVersion: "1.0.0 (1)")
        for key in RideLogColumns.keys {
            #expect(readme.contains(key))
        }
        #expect(readme.contains("UTC"))
    }

    // Entry names from the zip's central directory.
    private func zipEntryNames(_ data: Data) -> [String] {
        let bytes = [UInt8](data)
        var names: [String] = []
        var index = 0
        while index + 30 <= bytes.count {
            guard bytes[index] == 0x50, bytes[index + 1] == 0x4B, bytes[index + 2] == 0x01, bytes[index + 3] == 0x02 else {
                index += 1
                continue
            }
            // Central directory entry: name length at offset 28, name at offset 46.
            let length = Int(bytes[index + 28]) | Int(bytes[index + 29]) << 8
            let start = index + 46
            if start + length <= bytes.count, let name = String(bytes: bytes[start..<start + length], encoding: .utf8) {
                names.append(name)
            }
            index = start + length
        }
        return names
    }
}

private final class ProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [RideLogArchive.Progress] = []

    func append(_ progress: RideLogArchive.Progress) {
        lock.withLock { stored.append(progress) }
    }

    var values: [RideLogArchive.Progress] {
        lock.withLock { stored }
    }
}
