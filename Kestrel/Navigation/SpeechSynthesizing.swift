import AVFoundation

@MainActor
protocol SpeechSynthesizing: AnyObject {
    // Called once per utterance, when it finishes or is stopped.
    var onFinish: ((UUID) -> Void)? { get set }
    func speak(_ text: String, id: UUID)
    func stop()
    func releaseAudio()
}

// Speech ducks other audio and plays through the current route, Bluetooth helmet headsets included.
// The audio session is active only while speaking, so music returns to full volume afterwards.
@MainActor
final class SystemSpeechSynthesizer: NSObject, SpeechSynthesizing {
    var onFinish: ((UUID) -> Void)?

    private let synthesizer = AVSpeechSynthesizer()
    private let audioSession = AVAudioSession.sharedInstance()
    private var utterances: [ObjectIdentifier: UUID] = [:]
    private var isAudioActive = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String, id: UUID) {
        activateAudio()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
        utterances[ObjectIdentifier(utterance)] = id
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    func releaseAudio() {
        guard isAudioActive, !synthesizer.isSpeaking else { return }
        try? audioSession.setActive(false, options: .notifyOthersOnDeactivation)
        isAudioActive = false
    }

    private func activateAudio() {
        guard !isAudioActive else { return }
        do {
            try audioSession.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            try audioSession.setActive(true)
            isAudioActive = true
        } catch {
            isAudioActive = false
        }
    }

    private func finish(_ key: ObjectIdentifier) {
        guard let id = utterances.removeValue(forKey: key) else { return }
        onFinish?(id)
    }
}

extension SystemSpeechSynthesizer: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let key = ObjectIdentifier(utterance)
        Task { @MainActor in self.finish(key) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let key = ObjectIdentifier(utterance)
        Task { @MainActor in self.finish(key) }
    }
}
