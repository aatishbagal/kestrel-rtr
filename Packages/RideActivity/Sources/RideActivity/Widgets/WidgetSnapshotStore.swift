import Foundation

// One file in the app group container. Only the app writes it; a reader that finds it missing, damaged or written by a
// newer version gets nil and shows its empty state.
public struct WidgetSnapshotStore: Sendable {
    // KESTREL_APP_GROUP from Config/, written into each target's Info.plist.
    public static let appGroup = Bundle.main.object(forInfoDictionaryKey: "KestrelAppGroup") as? String ?? "group.com.example.kestrel"
    public static let shared = WidgetSnapshotStore(
        directory: FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appending(path: "Widgets", directoryHint: .isDirectory)
    )

    static let fileName = "snapshot.json"

    private struct Header: Decodable {
        let version: Int
    }

    let directory: URL?

    public init(directory: URL?) {
        self.directory = directory
    }

    public var map: WidgetMapCache {
        WidgetMapCache(directory: directory)
    }

    public var isAvailable: Bool {
        directory != nil
    }

    public func load() -> WidgetSnapshot? {
        guard let directory, let data = try? Data(contentsOf: directory.appending(path: Self.fileName)) else { return nil }
        return Self.decode(data)
    }

    public func save(_ snapshot: WidgetSnapshot) throws {
        guard var directory else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        // Readable while the phone is locked, so the lock screen widgets can read it.
        try Self.encode(snapshot).write(
            to: directory.appending(path: Self.fileName),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
        map.keepOnly(for: snapshot.parked)
    }

    static func encode(_ snapshot: WidgetSnapshot) throws -> Data {
        try JSONEncoder().encode(snapshot)
    }

    static func decode(_ data: Data) -> WidgetSnapshot? {
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data), header.version <= WidgetSnapshot.currentVersion else { return nil }
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }
}
