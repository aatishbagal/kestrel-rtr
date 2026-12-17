import BikeKit
import Foundation

// Stands where the real radio would be in demo mode. It never creates a CBCentralManager, so nothing in demo mode
// can scan, connect, write or ask for Bluetooth.
final class InertBikeTransport: BikeTransport {
    var onEvent: ((BikeTransportEvent) -> Void)?
    let radioState = BikeRadioState.unknown

    func activate() {}
    func startScan() {}
    func stopScan() {}
    func connect(_ peripheral: UUID) -> Bool { false }
    func retrieve(_ peripheral: UUID) -> Bool { false }
    func cancelConnection(_ peripheral: UUID) {}
    func discoverGATT(_ peripheral: UUID) {}
    func enableNotifications(_ peripheral: UUID, for characteristic: BikeCharacteristicID) {}
    func read(_ peripheral: UUID, _ characteristic: BikeCharacteristicID) {}
    func canSendWriteWithoutResponse(_ peripheral: UUID) -> Bool { false }

    func write(_ record: BikeWriteRecord, to characteristic: BikeCharacteristicID, type: BikeWriteType, on peripheral: UUID) throws(BikeWriteError) {
        throw .notConnected
    }
}
