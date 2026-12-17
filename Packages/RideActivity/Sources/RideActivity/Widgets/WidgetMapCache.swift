import Foundation

// The picture of the parked spot's map, next to the snapshot, so it is drawn once per parking and widget size. It is
// removed as soon as the bike is parked somewhere else or the parked spot is cleared.
public struct WidgetMapCache: Sendable {
    public struct Key: Codable, Hashable, Sendable {
        public let latitude: Double
        public let longitude: Double
        public let width: Double
        public let height: Double
        public let scale: Double

        public init(location: WidgetSnapshot.Location, width: Double, height: Double, scale: Double) {
            latitude = location.latitude
            longitude = location.longitude
            self.width = width
            self.height = height
            self.scale = scale
        }
    }

    private struct Entry: Codable {
        let key: Key
        let image: Data
    }

    static let fileName = "map.plist"

    let directory: URL?

    private var file: URL? {
        directory?.appending(path: Self.fileName)
    }

    private var entry: Entry? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? PropertyListDecoder().decode(Entry.self, from: data)
    }

    public func image(for key: Key) -> Data? {
        guard let entry, entry.key == key else { return nil }
        return entry.image
    }

    public func save(_ image: Data, for key: Key) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let file, let data = try? encoder.encode(Entry(key: key, image: image)) else { return }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func keepOnly(for parked: WidgetSnapshot.Location?) {
        guard let file, let key = entry?.key else { return }
        if key.latitude != parked?.latitude || key.longitude != parked?.longitude {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
