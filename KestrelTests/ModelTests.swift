import Foundation
import RideActivity
import SwiftData
import Testing
@testable import Kestrel

private func makeContext() throws -> ModelContext {
    ModelContext(try ModelContainer.kestrelInMemory())
}

@Suite struct RideTests {
    @Test func roundTripsEveryField() throws {
        let context = try makeContext()
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        let samples = [
            RideSample(timestamp: start, latitude: 18.52, longitude: 73.85, gpsSpeed: 0, rpm: 1400, gear: 0),
            RideSample(timestamp: start.addingTimeInterval(1), gpsSpeed: 12.5, bikeSpeed: 12, rpm: 3200, gear: 1, heartRate: 110),
        ]
        let ride = Ride(
            kind: .sortie,
            startDate: start,
            endDate: start.addingTimeInterval(2100),
            distance: 10_300,
            duration: 1979,
            averageSpeed: 18.7,
            topSpeed: 74,
            best0to60: 9.9,
            maxRPM: 5000,
            maxLean: -19,
            maxGForce: 1.11,
            altitudeGain: 42,
            maxAltitude: 612,
            averageHeartRate: 104,
            maxHeartRate: 138,
            phoneMounted: true,
            navigatedTo: "Balaji Nagar",
            routeThumbnail: Data([1, 2, 3]),
            samples: try RideSampleCodec.compress(samples)
        )
        context.insert(ride)
        try context.save()

        let fetched = try #require(try context.fetch(FetchDescriptor<Ride>()).first)
        #expect(fetched.id == ride.id)
        #expect(fetched.kind == .sortie)
        #expect(fetched.name == Ride.defaultName(for: .sortie, startingAt: start))
        #expect(fetched.startDate == start)
        #expect(fetched.elapsedTime == 2100)
        #expect(fetched.distance == 10_300)
        #expect(fetched.duration == 1979)
        #expect(fetched.averageSpeed == 18.7)
        #expect(fetched.topSpeed == 74)
        #expect(fetched.best0to60 == 9.9)
        #expect(fetched.maxRPM == 5000)
        #expect(fetched.maxLean == -19)
        #expect(fetched.maxGForce == 1.11)
        #expect(fetched.altitudeGain == 42)
        #expect(fetched.maxAltitude == 612)
        #expect(fetched.averageHeartRate == 104)
        #expect(fetched.maxHeartRate == 138)
        #expect(fetched.phoneMounted)
        #expect(fetched.navigatedTo == "Balaji Nagar")
        #expect(fetched.routeThumbnail == Data([1, 2, 3]))
        #expect(try RideSampleCodec.decompress(try #require(fetched.samples)) == samples)
    }

    @Test func optionalFieldsStayNil() throws {
        let context = try makeContext()
        context.insert(Ride(kind: .auto, startDate: .now, endDate: .now))
        try context.save()

        let fetched = try #require(try context.fetch(FetchDescriptor<Ride>()).first)
        #expect(fetched.kind == .auto)
        #expect(fetched.name.hasPrefix("Ride · "))
        #expect(fetched.best0to60 == nil)
        #expect(fetched.maxLean == nil)
        #expect(fetched.maxGForce == nil)
        #expect(fetched.averageHeartRate == nil)
        #expect(fetched.phoneMounted == false)
        #expect(fetched.samples == nil)
    }

    @Test func customNameOverridesDefault() {
        let ride = Ride(kind: .auto, name: "Morning commute", startDate: .now, endDate: .now)
        #expect(ride.name == "Morning commute")
    }
}

@Suite struct PlaceTests {
    @Test func roundTripsEveryField() throws {
        let context = try makeContext()
        let created = Date(timeIntervalSince1970: 1_790_000_000)
        context.insert(Place(kind: .pinned, name: "Work", latitude: 18.59, longitude: 73.74, createdAt: created, sortOrder: 2))
        try context.save()

        let fetched = try #require(try context.fetch(FetchDescriptor<Place>()).first)
        #expect(fetched.kind == .pinned)
        #expect(fetched.name == "Work")
        #expect(fetched.latitude == 18.59)
        #expect(fetched.longitude == 73.74)
        #expect(fetched.createdAt == created)
        #expect(fetched.sortOrder == 2)
    }

    @Test func settingParkedReplacesThePreviousOne() throws {
        let context = try makeContext()
        context.insert(Place(kind: .pinned, name: "Home", latitude: 18.50, longitude: 73.80))
        try Place.setParked(name: "Balaji Nagar", latitude: 18.46, longitude: 73.85, at: .now.addingTimeInterval(-60), in: context)
        let latest = try Place.setParked(name: "FC Road", latitude: 18.52, longitude: 73.84, in: context)

        let parked = try Place.parkedPlaces(in: context)
        #expect(parked.count == 1)
        #expect(parked.first?.id == latest.id)
        #expect(try Place.currentParked(in: context)?.name == "FC Road")

        let pinned = try context.fetch(FetchDescriptor<Place>()).filter { $0.kind == .pinned }
        #expect(pinned.map(\.name) == ["Home"])
    }

    @Test func settingParkedCollapsesSyncedDuplicates() throws {
        let context = try makeContext()
        context.insert(Place(kind: .parked, name: "From iPhone", latitude: 18.46, longitude: 73.85))
        context.insert(Place(kind: .parked, name: "From iPad", latitude: 18.47, longitude: 73.86))
        try context.save()
        #expect(try Place.parkedPlaces(in: context).count == 2)

        try Place.setParked(name: "Balaji Nagar", latitude: 18.46, longitude: 73.85, in: context)
        #expect(try Place.parkedPlaces(in: context).map(\.name) == ["Balaji Nagar"])
    }
}

@Suite struct BikeTests {
    @Test func defaultsToTheRTR() throws {
        let context = try makeContext()
        context.insert(Bike())
        try context.save()

        let fetched = try #require(try context.fetch(FetchDescriptor<Bike>()).first)
        #expect(fetched.displayName == "RTR 200 4V")
        #expect(fetched.peripheralIdentifier == nil)
        #expect(fetched.photo == nil)
    }

    @Test func withoutARecordTheNameIsTheDefault() throws {
        #expect(Bike.displayName(in: try makeContext()) == Bike.defaultDisplayName)
    }

    @Test func renamingCreatesOneRecordAndKeepsIt() throws {
        let context = try makeContext()
        try Bike.rename(to: "  Test Bike ", in: context)
        #expect(Bike.displayName(in: context) == "Test Bike")

        try #require(try context.fetch(FetchDescriptor<Bike>()).first).peripheralIdentifier = "kept"
        try Bike.rename(to: "Second Name", in: context)
        let bikes = try context.fetch(FetchDescriptor<Bike>())
        #expect(bikes.map(\.displayName) == ["Second Name"])
        #expect(bikes.first?.peripheralIdentifier == "kept")
    }

    @Test func anEmptyNameGoesBackToTheDefault() throws {
        let context = try makeContext()
        try Bike.rename(to: "Test Bike", in: context)
        try Bike.rename(to: "   ", in: context)
        #expect(Bike.displayName(in: context) == Bike.defaultDisplayName)
        #expect(try context.fetch(FetchDescriptor<Bike>()).count == 1)
    }

    @Test func twoSyncedRecordsShareOneName() throws {
        let context = try makeContext()
        context.insert(Bike())
        context.insert(Bike(displayName: "Test Bike"))
        try context.save()
        #expect(Bike.displayName(in: context) == "Test Bike")

        try Bike.rename(to: "Second Name", in: context)
        #expect(try context.fetch(FetchDescriptor<Bike>()).map(\.displayName) == ["Second Name", "Second Name"])
    }
}

@Suite struct CloudKitCompatibilityTests {
    @Test func everyAttributeIsOptionalOrDefaulted() {
        for entity in Schema.kestrel.entities {
            for attribute in entity.attributes {
                #expect(
                    attribute.isOptional || attribute.defaultValue != nil,
                    "\(entity.name).\(attribute.name) needs to be optional or have a default value"
                )
            }
        }
    }

    @Test func everyRelationshipIsOptional() {
        for entity in Schema.kestrel.entities {
            for relationship in entity.relationships {
                #expect(relationship.isOptional, "\(entity.name).\(relationship.name) needs to be optional")
            }
        }
    }

    @Test func nothingIsUnique() {
        for entity in Schema.kestrel.entities {
            #expect(entity.uniquenessConstraints.isEmpty, "\(entity.name) has a uniqueness constraint")
            for attribute in entity.attributes {
                #expect(!attribute.isUnique, "\(entity.name).\(attribute.name) is marked unique")
            }
        }
    }

    @Test func samplesAndPhotoUseExternalStorage() throws {
        let ride = try #require(Schema.kestrel.entitiesByName["Ride"]?.attributesByName["samples"])
        let photo = try #require(Schema.kestrel.entitiesByName["Bike"]?.attributesByName["photo"])
        #expect(ride.options.contains(.externalStorage))
        #expect(photo.options.contains(.externalStorage))
    }

    @Test func persistentStoreIsOnDiskAndInMemoryStoreNeverSyncs() {
        #expect(ModelConfiguration.kestrel.isStoredInMemoryOnly == false)
        #expect(ModelConfiguration.kestrelInMemory.isStoredInMemoryOnly)
        #expect(ModelConfiguration.kestrelInMemory.cloudKitContainerIdentifier == nil)
    }

    @Test func entitlementsPointAtTheKestrelContainer() throws {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Kestrel/Kestrel.entitlements")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any]
        let containers = plist?["com.apple.developer.icloud-container-identifiers"] as? [String]
        let services = plist?["com.apple.developer.icloud-services"] as? [String]
        #expect(containers?.first == "$(KESTREL_ICLOUD_CONTAINER)")
        #expect(services?.contains("CloudKit") == true)
    }

    @Test func appGroupComesFromTheBuildSetting() {
        let fromInfoPlist = Bundle.main.object(forInfoDictionaryKey: "KestrelAppGroup") as? String
        #expect(fromInfoPlist == WidgetSnapshotStore.appGroup)
        #expect(fromInfoPlist?.hasPrefix("group.") == true)
        #expect(fromInfoPlist?.contains("$(") == false)
    }
}

@Suite struct RideSampleCodecTests {
    @Test func roundTrips() throws {
        let samples = (0..<200).map { RideSample(timestamp: Date(timeIntervalSince1970: Double($0)), gpsSpeed: Double($0 % 60), rpm: 2000 + $0 * 10, gear: $0 % 5 + 1) }
        let data = try RideSampleCodec.compress(samples)
        #expect(try RideSampleCodec.decompress(data) == samples)
    }
}

@Suite struct PreviewSeedDataTests {
    @Test func seedsVariedRidesAndPlaces() throws {
        let container = try PreviewSeedData.makeContainer()
        let context = container.mainContext

        let rides = try context.fetch(FetchDescriptor<Ride>())
        #expect(rides.contains { $0.kind == .auto })
        #expect(rides.contains { $0.kind == .sortie })
        #expect(rides.contains { $0.phoneMounted && $0.maxLean != nil })
        #expect(rides.contains { !$0.phoneMounted && $0.maxLean == nil })
        #expect(rides.contains { $0.averageHeartRate != nil })
        #expect(rides.contains { $0.best0to60 == nil })
        #expect(rides.allSatisfy { $0.endDate > $0.startDate && $0.distance > 0 && $0.duration > 0 })

        let months = Set(rides.map { Calendar.current.dateComponents([.year, .month], from: $0.startDate) })
        #expect(months.count >= 2)

        let sampled = try #require(rides.first { $0.samples != nil })
        #expect(try !RideSampleCodec.decompress(try #require(sampled.samples)).isEmpty)

        let places = try context.fetch(FetchDescriptor<Place>())
        #expect(places.filter { $0.kind == .parked }.count == 1)
        #expect(places.contains { $0.kind == .pinned })

        #expect(try context.fetch(FetchDescriptor<Bike>()).count == 1)
    }
}
