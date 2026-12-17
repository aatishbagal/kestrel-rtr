import Foundation

public enum WatchCommand: String, Codable, Hashable, Sendable, CaseIterable {
    case repeatInstruction
}

public struct WatchCommandMessage: Codable, Hashable, Sendable {
    public var version: Int
    public var command: WatchCommand
    public var sentAt: Date

    public init(command: WatchCommand, sentAt: Date = .now, version: Int = WatchState.currentVersion) {
        self.version = version
        self.command = command
        self.sentAt = sentAt
    }
}
