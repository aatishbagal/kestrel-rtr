import CoreBluetooth
import Foundation

// A thin CoreBluetooth wrapper behind BikeTransport. The central manager runs on the main queue and is
// created on activate(), so the Bluetooth permission prompt only appears once the real bike is selected or
// pairing starts. With a restoration identifier, iOS can relaunch Kestrel for the bike and hand back the
// peripherals it kept; the app must then activate at launch with the same identifier.
@MainActor
public final class CoreBluetoothTransport: NSObject, BikeTransport {
    public static let restorationIdentifier = "KestrelBikeCentral"

    public var onEvent: ((BikeTransportEvent) -> Void)?
    public private(set) var radioState = BikeRadioState.unknown

    private let restorationIdentifier: String?
    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var pendingCharacteristicDiscovery: [UUID: Set<CBUUID>] = [:]

    public init(restorationIdentifier: String? = nil) {
        self.restorationIdentifier = restorationIdentifier
        super.init()
    }

    public func activate() {
        guard central == nil else { return }
        let options = restorationIdentifier.map { [CBCentralManagerOptionRestoreIdentifierKey: $0] }
        central = CBCentralManager(delegate: self, queue: nil, options: options)
    }

    public func startScan() {
        guard let central, central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: nil, options: nil)
    }

    public func stopScan() {
        guard let central, central.isScanning else { return }
        central.stopScan()
    }

    public func connect(_ peripheral: UUID) -> Bool {
        guard let central, let target = peripherals[peripheral] else { return false }
        target.delegate = self
        central.connect(target, options: nil)
        return true
    }

    public func retrieve(_ peripheral: UUID) -> Bool {
        guard let central, central.state == .poweredOn,
              let found = central.retrievePeripherals(withIdentifiers: [peripheral]).first else { return false }
        peripherals[peripheral] = found
        return true
    }

    public func cancelConnection(_ peripheral: UUID) {
        guard let central, let target = peripherals[peripheral] else { return }
        central.cancelPeripheralConnection(target)
    }

    public func discoverGATT(_ peripheral: UUID) {
        pendingCharacteristicDiscovery[peripheral] = nil
        peripherals[peripheral]?.discoverServices(nil)
    }

    public func enableNotifications(_ peripheral: UUID, for characteristic: BikeCharacteristicID) {
        guard let target = peripherals[peripheral], let found = Self.find(characteristic, in: target) else {
            onEvent?(.notifyStateChanged(peripheral, characteristic, .failure(BikeTransportError(message: "Characteristic not found"))))
            return
        }
        target.setNotifyValue(true, for: found)
    }

    public func read(_ peripheral: UUID, _ characteristic: BikeCharacteristicID) {
        guard let target = peripherals[peripheral], let found = Self.find(characteristic, in: target) else {
            onEvent?(.valueUpdated(peripheral, characteristic, .failure(BikeTransportError(message: "Characteristic not found"))))
            return
        }
        target.readValue(for: found)
    }

    public func canSendWriteWithoutResponse(_ peripheral: UUID) -> Bool {
        peripherals[peripheral]?.canSendWriteWithoutResponse ?? false
    }

    // Validated again here so that no caller can reach writeValue with another characteristic or type.
    // A write without response gets no acknowledgement from the bike; CoreBluetooth only accepts it.
    public func write(_ record: BikeWriteRecord, to characteristic: BikeCharacteristicID, type: BikeWriteType, on peripheral: UUID) throws(BikeWriteError) {
        try BikeWritePolicy.validate(characteristic, type: type)
        guard let target = peripherals[peripheral], target.state == .connected else { throw .notConnected }
        guard let found = Self.find(characteristic, in: target), found.properties.contains(.writeWithoutResponse) else { throw .characteristicMissing }
        guard target.canSendWriteWithoutResponse else { throw .notReady }
        target.writeValue(Data(record.bytes), for: found, type: .withoutResponse)
    }

    private static func find(_ id: BikeCharacteristicID, in peripheral: CBPeripheral) -> CBCharacteristic? {
        peripheral.services?
            .first { $0.uuid.uuidString.uppercased() == id.service }?
            .characteristics?
            .first { $0.uuid.uuidString.uppercased() == id.characteristic }
    }

    private static func id(of characteristic: CBCharacteristic) -> BikeCharacteristicID {
        BikeCharacteristicID(
            service: characteristic.service?.uuid.uuidString ?? "",
            characteristic: characteristic.uuid.uuidString
        )
    }

    private static func transportError(_ error: (any Error)?) -> BikeTransportError? {
        guard let error else { return nil }
        let nsError = error as NSError
        let pairingCodes = [CBATTError.insufficientAuthentication.rawValue, CBATTError.insufficientEncryption.rawValue]
        let requiresPairing = (nsError.domain == CBATTErrorDomain && pairingCodes.contains(nsError.code))
            || (nsError.domain == CBErrorDomain && nsError.code == CBError.peerRemovedPairingInformation.rawValue)
        let isConnectionTimeout = nsError.domain == CBErrorDomain && nsError.code == CBError.connectionTimeout.rawValue
        return BikeTransportError(
            message: "\(nsError.domain) \(nsError.code): \(nsError.localizedDescription)",
            requiresPairing: requiresPairing,
            isConnectionTimeout: isConnectionTimeout,
            cbErrorCode: nsError.domain == CBErrorDomain ? nsError.code : nil
        )
    }

    private static func radioState(_ state: CBManagerState) -> BikeRadioState {
        switch state {
        case .resetting: .resetting
        case .unsupported: .unsupported
        case .unauthorized: .unauthorized
        case .poweredOff: .poweredOff
        case .poweredOn: .poweredOn
        default: .unknown
        }
    }

    private static func linkState(_ state: CBPeripheralState) -> BikeRestoredPeripheral.LinkState {
        switch state {
        case .connected: .connected
        case .connecting: .connecting
        case .disconnecting: .disconnecting
        default: .disconnected
        }
    }

    private func gattTable(of peripheral: CBPeripheral) -> [BikeGATTService] {
        (peripheral.services ?? []).map { service in
            BikeGATTService(
                uuid: service.uuid.uuidString,
                characteristics: (service.characteristics ?? []).map {
                    BikeGATTCharacteristic(uuid: $0.uuid.uuidString, properties: BikeCharacteristicProperties(rawValue: UInt16($0.properties.rawValue & 0xFF)))
                }
            )
        }
    }
}

// The central manager uses the main queue, so its callbacks arrive on the main actor.
extension CoreBluetoothTransport: @MainActor CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        radioState = Self.radioState(central.state)
        onEvent?(.radioStateChanged(radioState))
    }

    public func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        for peripheral in restored {
            peripheral.delegate = self
            peripherals[peripheral.identifier] = peripheral
        }
        onEvent?(.restored(restored.map { BikeRestoredPeripheral(id: $0.identifier, state: Self.linkState($0.state)) }))
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = [localName, peripheral.name].compactMap { $0 }.first { BikeIdentifierMask.isBikeName($0) }
        let rssi = RSSI.intValue
        guard let name else { return }
        peripherals[peripheral.identifier] = peripheral
        onEvent?(.discovered(BikeAdvertisement(id: peripheral.identifier, name: name, rssi: rssi)))
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        onEvent?(.connected(peripheral.identifier))
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        onEvent?(.failedToConnect(peripheral.identifier, Self.transportError(error)))
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        onEvent?(.disconnected(peripheral.identifier, Self.transportError(error)))
    }
}

extension CoreBluetoothTransport: @MainActor CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        let id = peripheral.identifier
        if let failure = Self.transportError(error) {
            onEvent?(.discoveredGATT(id, .failure(failure)))
            return
        }
        let services = peripheral.services ?? []
        guard !services.isEmpty else {
            onEvent?(.discoveredGATT(id, .success([])))
            return
        }
        pendingCharacteristicDiscovery[id] = Set(services.map(\.uuid))
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        let id = peripheral.identifier
        guard var pending = pendingCharacteristicDiscovery[id] else { return }
        if let failure = Self.transportError(error) {
            pendingCharacteristicDiscovery[id] = nil
            onEvent?(.discoveredGATT(id, .failure(failure)))
            return
        }
        pending.remove(service.uuid)
        pendingCharacteristicDiscovery[id] = pending
        guard pending.isEmpty else { return }
        pendingCharacteristicDiscovery[id] = nil
        onEvent?(.discoveredGATT(id, .success(gattTable(of: peripheral))))
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?) {
        let result: Result<Bool, BikeTransportError> = Self.transportError(error).map { .failure($0) } ?? .success(characteristic.isNotifying)
        onEvent?(.notifyStateChanged(peripheral.identifier, Self.id(of: characteristic), result))
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        let result: Result<[UInt8], BikeTransportError> = Self.transportError(error).map { .failure($0) } ?? .success(Array(characteristic.value ?? Data()))
        onEvent?(.valueUpdated(peripheral.identifier, Self.id(of: characteristic), result))
    }
}
