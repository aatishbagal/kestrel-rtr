// Models the 20-byte 5B...FF checksummed frame family, not the N112 (service 5500) family.
// Synthetic message layouts for the developer screen. The data IDs come from the Jupiter report, and so
// does the network-type position (byte 11, 0x04 = 4G); every other byte position, unit and encoding here
// is a placeholder guess until milestone 3 checks it against the RTR.
public enum DataID {
    public static let phoneStatus: UInt8 = 0x4A
    public static let navigation: UInt8 = 0x5A
    public static let navigationSubtype: UInt8 = 0x4E
    public static let textRows: [UInt8] = [0x4F, 0x4C, 0x63]
    public static let telemetry: [UInt8] = [0x10, 0x11, 0x19]
}

public enum PacketKind: Hashable, Sendable {
    case phoneStatus
    case navigation
    case text
    case telemetry
    case unknown

    public init(dataID: UInt8) {
        self = switch dataID {
        case DataID.phoneStatus: .phoneStatus
        case DataID.navigation: .navigation
        case _ where DataID.textRows.contains(dataID): .text
        case _ where DataID.telemetry.contains(dataID): .telemetry
        default: .unknown
        }
    }
}

extension Packet {
    public var kind: PacketKind {
        PacketKind(dataID: dataID)
    }
}

public struct PhoneStatusMessage: Hashable, Sendable {
    public static let networkTypeByte = 11
    public static let networkType4G: UInt8 = 0x04

    public var signalBars: UInt8
    public var batteryBars: UInt8
    public var temperatureCelsius: Int8
    public var hour: UInt8
    public var minute: UInt8
    public var day: UInt8
    public var month: UInt8
    public var year: UInt16
    public var networkType: UInt8

    public init(
        signalBars: UInt8 = 4,
        batteryBars: UInt8 = 5,
        temperatureCelsius: Int8 = 28,
        hour: UInt8 = 0,
        minute: UInt8 = 0,
        day: UInt8 = 1,
        month: UInt8 = 1,
        year: UInt16 = 2026,
        networkType: UInt8 = Self.networkType4G
    ) {
        self.signalBars = signalBars
        self.batteryBars = batteryBars
        self.temperatureCelsius = temperatureCelsius
        self.hour = hour
        self.minute = minute
        self.day = day
        self.month = month
        self.year = year
        self.networkType = networkType
    }

    public init?(_ packet: Packet) {
        guard packet.dataID == DataID.phoneStatus else { return nil }
        signalBars = packet[2]
        batteryBars = packet[3]
        temperatureCelsius = Int8(bitPattern: packet[4])
        hour = packet[5]
        minute = packet[6]
        networkType = packet[Self.networkTypeByte]
        day = packet[12]
        month = packet[13]
        year = 2000 + UInt16(packet[14])
    }

    public var packet: Packet {
        Packet(dataID: DataID.phoneStatus, fields: [
            2: signalBars,
            3: batteryBars,
            4: UInt8(bitPattern: temperatureCelsius),
            5: hour,
            6: minute,
            Self.networkTypeByte: networkType,
            12: day,
            13: month,
            14: UInt8(year % 100),
        ])
    }
}

public struct NavigationMessage: Hashable, Sendable {
    public var pictogramID: UInt8
    public var distanceToTurnMetres: UInt16
    public var remainingDistanceMetres: UInt32
    public var arrivalHour: UInt8
    public var arrivalMinute: UInt8

    public init(
        pictogramID: UInt8 = 0,
        distanceToTurnMetres: UInt16 = 300,
        remainingDistanceMetres: UInt32 = 8_100,
        arrivalHour: UInt8 = 9,
        arrivalMinute: UInt8 = 23
    ) {
        self.pictogramID = pictogramID
        self.distanceToTurnMetres = distanceToTurnMetres
        self.remainingDistanceMetres = remainingDistanceMetres
        self.arrivalHour = arrivalHour
        self.arrivalMinute = arrivalMinute
    }

    public init?(_ packet: Packet) {
        guard packet.dataID == DataID.navigation, packet[2] == DataID.navigationSubtype else { return nil }
        pictogramID = packet[3]
        distanceToTurnMetres = UInt16(packet[4]) << 8 | UInt16(packet[5])
        remainingDistanceMetres = (UInt32(packet[6]) << 8 | UInt32(packet[7])) * 100
        arrivalHour = packet[8]
        arrivalMinute = packet[9]
    }

    // Remaining distance travels in hundreds of metres, so it is rounded down to the nearest 100 m.
    public var packet: Packet {
        let remaining = UInt16(clamping: remainingDistanceMetres / 100)
        return Packet(dataID: DataID.navigation, fields: [
            2: DataID.navigationSubtype,
            3: pictogramID,
            4: UInt8(distanceToTurnMetres >> 8),
            5: UInt8(truncatingIfNeeded: distanceToTurnMetres),
            6: UInt8(remaining >> 8),
            7: UInt8(truncatingIfNeeded: remaining),
            8: arrivalHour,
            9: arrivalMinute,
        ])
    }
}

// A 16-byte payload can't hold a 17-character row, so a row is split across packets: byte 2 is the
// part number, byte 3 the row's total UTF-8 length, and bytes 4 to 17 carry up to 14 bytes of text.
public struct TextRowMessage: Hashable, Sendable {
    public static let characterLimit = 17
    public static let bytesPerPacket = 14

    public var text: String
    public var dataID: UInt8

    public init(text: String, dataID: UInt8 = DataID.textRows[0]) {
        self.text = text
        self.dataID = dataID
    }

    public var utf8Length: Int {
        text.utf8.count
    }

    public var packets: [Packet] {
        let bytes = Array(text.utf8)
        let total = UInt8(clamping: bytes.count)
        let chunks = stride(from: 0, to: max(bytes.count, 1), by: Self.bytesPerPacket).map {
            Array(bytes[$0..<min($0 + Self.bytesPerPacket, bytes.count)])
        }
        return chunks.enumerated().map { part, chunk in
            Packet(dataID: dataID, payload: [UInt8(part), total] + chunk)!
        }
    }

    public struct Part: Hashable, Sendable {
        public let index: Int
        public let count: Int
        public let bytes: [UInt8]

        public init?(_ packet: Packet) {
            guard DataID.textRows.contains(packet.dataID) else { return nil }
            let total = Int(packet[3])
            index = Int(packet[2])
            count = max(1, (total + TextRowMessage.bytesPerPacket - 1) / TextRowMessage.bytesPerPacket)
            let start = index * TextRowMessage.bytesPerPacket
            let length = min(max(total - start, 0), TextRowMessage.bytesPerPacket)
            bytes = Array(packet.payload[2..<2 + length])
        }
    }
}

// Jupiter's telemetry packets carry odometer, fuel and service data. Speed, RPM and gear are invented
// here so the mock bike has something to report.
public struct TelemetryMessage: Hashable, Sendable {
    public static let neutral: UInt8 = 0

    public var speedKmh: UInt8
    public var rpm: UInt16
    public var gear: UInt8

    public init(speedKmh: UInt8, rpm: UInt16, gear: UInt8) {
        self.speedKmh = speedKmh
        self.rpm = rpm
        self.gear = gear
    }

    public init?(_ packet: Packet) {
        guard packet.dataID == DataID.telemetry[0] else { return nil }
        speedKmh = packet[2]
        rpm = UInt16(packet[3]) << 8 | UInt16(packet[4])
        gear = packet[5]
    }

    public var packet: Packet {
        Packet(dataID: DataID.telemetry[0], fields: [
            2: speedKmh,
            3: UInt8(rpm >> 8),
            4: UInt8(truncatingIfNeeded: rpm),
            5: gear,
        ])
    }
}
