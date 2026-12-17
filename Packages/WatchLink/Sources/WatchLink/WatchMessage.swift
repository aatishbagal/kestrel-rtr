import Foundation

// The envelope sent through WatchConnectivity: a kind and a JSON payload, both property-list types.
public enum WatchMessage: Hashable, Sendable {
    case state(WatchState)
    case cue(WatchCueMessage)
    case command(WatchCommandMessage)

    public static let kindKey = "k"
    public static let payloadKey = "p"

    private enum Kind: String {
        case state
        case cue
        case command
    }

    private var kind: Kind {
        switch self {
        case .state: .state
        case .cue: .cue
        case .command: .command
        }
    }

    public func payload() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return switch self {
        case .state(let state): try encoder.encode(state)
        case .cue(let cue): try encoder.encode(cue)
        case .command(let command): try encoder.encode(command)
        }
    }

    public func dictionary() throws -> [String: Any] {
        [Self.kindKey: kind.rawValue, Self.payloadKey: try payload()]
    }

    // Nil for an unknown kind or a payload this side cannot read, which the receiver ignores.
    public init?(dictionary: [String: Any]) {
        guard let rawKind = dictionary[Self.kindKey] as? String,
              let kind = Kind(rawValue: rawKind),
              let payload = dictionary[Self.payloadKey] as? Data else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        switch kind {
        case .state:
            guard let state = try? decoder.decode(WatchState.self, from: payload) else { return nil }
            self = .state(state)
        case .cue:
            guard let cue = try? decoder.decode(WatchCueMessage.self, from: payload) else { return nil }
            self = .cue(cue)
        case .command:
            guard let command = try? decoder.decode(WatchCommandMessage.self, from: payload) else { return nil }
            self = .command(command)
        }
    }
}
