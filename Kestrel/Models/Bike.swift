import Foundation
import SwiftData

@Model
final class Bike {
    static let defaultDisplayName = "RTR 200 4V"

    var peripheralIdentifier: String?
    var displayName: String = Bike.defaultDisplayName
    @Attribute(.externalStorage) var photo: Data?

    init(peripheralIdentifier: String? = nil, displayName: String = Bike.defaultDisplayName, photo: Data? = nil) {
        self.peripheralIdentifier = peripheralIdentifier
        self.displayName = displayName
        self.photo = photo
    }
}
