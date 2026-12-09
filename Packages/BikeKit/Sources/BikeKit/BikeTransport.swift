import Foundation

public enum BikeRadioState: Hashable, Sendable {
    case unknown
    case resetting
    case unsupported
    case unauthorized
    case poweredOff
    case poweredOn
}

public struct BikeAdvertisement: Hashable, Sendable, Identifiable {
    public let id: UUID
    public let name: String
    public let rssi: Int

    public init(id: UUID, name: String, rssi: Int) {
        self.id = id
        self.name = name
        self.rssi = rssi
    }

    public var maskedName: String {
        BikeIdentifierMask.maskedName(name)
    }
}

public struct BikeCharacteristicProperties: OptionSet, Hashable, Sendable {
    public let rawValue: UInt16

    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }

    public static let broadcast = Self(rawValue: 1 << 0)
    public static let read = Self(rawValue: 1 << 1)
    public static let writeWithoutResponse = Self(rawValue: 1 << 2)
    public static let write = Self(rawValue: 1 << 3)
    public static let notify = Self(rawValue: 1 << 4)
    public static let indicate = Self(rawValue: 1 << 5)
    public static let authenticatedSignedWrites = Self(rawValue: 1 << 6)
    public static let extendedProperties = Self(rawValue: 1 << 7)

    static let names: [(Self, String)] = [
        (.broadcast, "broadcast"),
        (.read, "read"),
        (.writeWithoutResponse, "write without response"),
        (.write, "write"),
        (.notify, "notify"),
        (.indicate, "indicate"),
        (.authenticatedSignedWrites, "signed write"),
        (.extendedProperties, "extended"),
    ]

    public var summary: String {
        let parts = Self.names.filter { contains($0.0) }.map(\.1)
        return parts.isEmpty ? "none" : parts.joined(separator: ", ")
    }
}

public struct BikeGATTCharacteristic: Hashable, Sendable {
    public let uuid: String
    public let properties: BikeCharacteristicProperties

    public init(uuid: String, properties: BikeCharacteristicProperties) {
        self.uuid = uuid.uppercased()
        self.properties = properties
    }
}

public struct BikeGATTService: Hashable, Sendable {
    public let uuid: String
    public let characteristics: [BikeGATTCharacteristic]

    public init(uuid: String, characteristics: [BikeGATTCharacteristic]) {
        self.uuid = uuid.uppercased()
        self.characteristics = characteristics
    }
}

public struct BikeCharacteristicID: Hashable, Sendable {
    public let service: String
    public let characteristic: String

    public init(service: String, characteristic: String) {
        self.service = service.uppercased()
        self.characteristic = characteristic.uppercased()
    }
}

public struct BikeTransportError: Error, Hashable, Sendable {
    public let message: String
    // iOS reports insufficient authentication or encryption when the bike wants to pair.
    public let requiresPairing: Bool
    // CBError 6: the link timed out, which on this bike means it went silent or the ignition was turned off.
    public let isConnectionTimeout: Bool
    public let cbErrorCode: Int?

    public init(message: String, requiresPairing: Bool = false, isConnectionTimeout: Bool = false, cbErrorCode: Int? = nil) {
        self.message = message
        self.requiresPairing = requiresPairing
        self.isConnectionTimeout = isConnectionTimeout
        self.cbErrorCode = cbErrorCode
    }
}

// A peripheral iOS handed back when it relaunched Kestrel for Bluetooth, in the state iOS had it in.
public struct BikeRestoredPeripheral: Hashable, Sendable {
    public enum LinkState: Hashable, Sendable {
        case disconnected
        case connecting
        case connected
        case disconnecting
    }

    public let id: UUID
    public let state: LinkState

    public init(id: UUID, state: LinkState) {
        self.id = id
        self.state = state
    }
}

public enum BikeTransportEvent: Hashable, Sendable {
    case radioStateChanged(BikeRadioState)
    case restored([BikeRestoredPeripheral])
    case discovered(BikeAdvertisement)
    case connected(UUID)
    case failedToConnect(UUID, BikeTransportError?)
    case disconnected(UUID, BikeTransportError?)
    case discoveredGATT(UUID, Result<[BikeGATTService], BikeTransportError>)
    case notifyStateChanged(UUID, BikeCharacteristicID, Result<Bool, BikeTransportError>)
    case valueUpdated(UUID, BikeCharacteristicID, Result<[UInt8], BikeTransportError>)
}

// Everything BLEBikeService may ask of the radio: discovery, reads, notifications, and one write method
// that takes only an approved record and must refuse anything but 5502 without response.
@MainActor
public protocol BikeTransport: AnyObject {
    var onEvent: ((BikeTransportEvent) -> Void)? { get set }
    var radioState: BikeRadioState { get }

    func activate()
    func startScan()
    func stopScan()
    func connect(_ peripheral: UUID) -> Bool
    func retrieve(_ peripheral: UUID) -> Bool
    func cancelConnection(_ peripheral: UUID)
    func discoverGATT(_ peripheral: UUID)
    func enableNotifications(_ peripheral: UUID, for characteristic: BikeCharacteristicID)
    func read(_ peripheral: UUID, _ characteristic: BikeCharacteristicID)
    func canSendWriteWithoutResponse(_ peripheral: UUID) -> Bool
    func write(_ record: BikeWriteRecord, to characteristic: BikeCharacteristicID, type: BikeWriteType, on peripheral: UUID) throws(BikeWriteError)
}
