import Foundation

// Mirrors the WKHapticType cases the Watch plays, so the mapping can be tested without WatchKit.
public enum WatchHapticTone: String, CaseIterable, Hashable, Sendable {
    case navigationLeftTurn
    case navigationRightTurn
    case navigationGenericManeuver
    case failure
    case retry
    case success
}

// The single place the cue patterns are defined. Left and right differ in type and count,
// approaching and now differ in count (now is approaching played twice), and nothing repeats on its own.
public struct WatchHapticPattern: Hashable, Sendable {
    public static let pulseGap: TimeInterval = 0.6

    public var tone: WatchHapticTone
    public var count: Int

    public init(tone: WatchHapticTone, count: Int) {
        self.tone = tone
        self.count = count
    }

    public var tones: [WatchHapticTone] {
        Array(repeating: tone, count: count)
    }

    public var duration: TimeInterval {
        Double(max(count - 1, 0)) * Self.pulseGap
    }
}

extension WatchCue {
    public var hapticPattern: WatchHapticPattern {
        switch self {
        case .approachingTurn(let direction): WatchHapticPattern(tone: direction.turnTone, count: direction.approachingCount)
        case .turnNow(let direction): WatchHapticPattern(tone: direction.turnTone, count: direction.approachingCount * 2)
        case .disconnected: WatchHapticPattern(tone: .failure, count: 1)
        case .offRoute: WatchHapticPattern(tone: .retry, count: 1)
        case .arrived: WatchHapticPattern(tone: .success, count: 1)
        }
    }
}

extension WatchCue.Direction {
    var turnTone: WatchHapticTone {
        switch self {
        case .left: .navigationLeftTurn
        case .right: .navigationRightTurn
        case .neutral: .navigationGenericManeuver
        }
    }

    var approachingCount: Int {
        switch self {
        case .left: 1
        case .right: 2
        case .neutral: 1
        }
    }
}
