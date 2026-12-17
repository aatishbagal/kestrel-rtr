import Foundation
import NavKit

// Speaks guidance events. At most one instruction waits behind the one being spoken:
// a newer one replaces it, and a maneuver-now instruction cuts off a distance reminder.
@MainActor
@Observable
final class VoiceGuide {
    struct Instruction: Hashable {
        enum Kind: Hashable {
            case reminder
            case now
            case status
        }

        var text: String
        var kind: Kind
    }

    private enum SpokenKey: Hashable {
        case approaching(GeoCoordinate, ManeuverType, threshold: Double)
        case now(GeoCoordinate, ManeuverType)
    }

    private enum EpisodeKey: Hashable {
        case rerouting
        case rerouteFailed
    }

    // Mutes this navigation session only; the stored Voice guidance setting is left alone.
    var isMuted = false {
        didSet { if isMuted { silence() } }
    }

    private(set) var lastSpokenLine: String?
    private(set) var pending: Instruction?

    @ObservationIgnored private let synthesizer: any SpeechSynthesizing
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let locale: Locale
    @ObservationIgnored private var current: (id: UUID, instruction: Instruction)?
    @ObservationIgnored private var spoken: Set<SpokenKey> = []
    @ObservationIgnored private var episode: Set<EpisodeKey> = []
    @ObservationIgnored private var subscription: Task<Void, Never>?

    init(synthesizer: any SpeechSynthesizing, defaults: UserDefaults = .standard, locale: Locale = .current) {
        self.synthesizer = synthesizer
        self.defaults = defaults
        self.locale = locale
        synthesizer.onFinish = { [weak self] id in
            self?.finished(id)
        }
    }

    var isEnabled: Bool {
        defaults.object(forKey: SettingsKeys.voiceGuidance) as? Bool ?? true
    }

    var isActive: Bool {
        isEnabled && !isMuted
    }

    var speaking: Instruction? {
        current?.instruction
    }

    func follow(_ guidance: GuidanceEngine) {
        subscription?.cancel()
        let events = guidance.events()
        subscription = Task { [weak self, weak guidance] in
            for await event in events {
                self?.handle(event, status: guidance?.state.status)
            }
        }
    }

    func stop() {
        subscription?.cancel()
        subscription = nil
        silence()
    }

    // The engine reports every failed reroute attempt; only the one that ends retrying is spoken.
    func handle(_ event: GuidanceEvent, status: RouteStatus? = nil) {
        guard let instruction = instruction(for: event.kind, status: status) else { return }
        guard isActive else {
            silence()
            return
        }
        enqueue(instruction)
    }

    // Speaks the next maneuver again on request (Double Tap on the Watch), with the same setting and mute as guidance.
    func repeatInstruction(for state: GuidanceState?) {
        guard let state, state.status != .arrived, let next = state.nextManeuver else { return }
        guard isActive else { return }
        enqueue(Instruction(text: GuidancePhrasing.approaching(next.maneuver, distance: next.distance, locale: locale), kind: .reminder))
    }

    private func instruction(for event: GuidanceEvent.Kind, status: RouteStatus?) -> Instruction? {
        let text = GuidancePhrasing.spokenLine(for: event, locale: locale) ?? ""
        switch event {
        case .approachingManeuver(let maneuver, let threshold, _):
            episode = []
            guard spoken.insert(.approaching(maneuver.coordinate, maneuver.type, threshold: threshold)).inserted else { return nil }
            return Instruction(text: text, kind: .reminder)
        case .maneuverNow(let maneuver):
            episode = []
            guard spoken.insert(.now(maneuver.coordinate, maneuver.type)).inserted else { return nil }
            return Instruction(text: text, kind: .now)
        case .rerouting:
            guard episode.insert(.rerouting).inserted else { return nil }
            return Instruction(text: text, kind: .status)
        case .rerouteFailed:
            guard status == .rerouteFailed, episode.insert(.rerouteFailed).inserted else { return nil }
            return Instruction(text: text, kind: .status)
        case .rerouted, .arrived:
            episode = []
            return Instruction(text: text, kind: .status)
        case .passedManeuver:
            episode = []
            return nil
        case .offRoute:
            return nil
        }
    }

    private func enqueue(_ instruction: Instruction) {
        guard let current else {
            start(instruction)
            return
        }
        if instruction.kind == .now, current.instruction.kind == .reminder {
            pending = nil
            self.current = nil
            synthesizer.stop()
            start(instruction)
            return
        }
        pending = instruction
    }

    private func start(_ instruction: Instruction) {
        let id = UUID()
        current = (id, instruction)
        lastSpokenLine = instruction.text
        synthesizer.speak(instruction.text, id: id)
    }

    private func finished(_ id: UUID) {
        guard let current else {
            synthesizer.releaseAudio()
            return
        }
        guard current.id == id else { return }
        self.current = nil
        if let next = pending {
            pending = nil
            start(next)
        } else {
            synthesizer.releaseAudio()
        }
    }

    private func silence() {
        pending = nil
        guard current != nil else { return }
        current = nil
        synthesizer.stop()
    }
}
