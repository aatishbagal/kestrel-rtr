import SwiftUI

struct NavigationMapButtons: View {
    let showsRecenter: Bool
    let isOverview: Bool
    let isVoiceAvailable: Bool
    let isMuted: Bool
    let recenter: () -> Void
    let toggleOverview: () -> Void
    let toggleMute: () -> Void

    var body: some View {
        VStack(spacing: BentoGrid.spacing) {
            if showsRecenter {
                MapButton("Recenter", systemImage: "location", action: recenter)
                    .accessibilityHint("Follows your position again")
            }
            MapButton(isOverview ? "Exit route overview" : "Route overview", systemImage: isOverview ? "map.fill" : "map", action: toggleOverview)
            if isVoiceAvailable {
                MapButton(isMuted ? "Unmute voice guidance" : "Mute voice guidance", systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", action: toggleMute)
            } else {
                MapButton("Voice guidance off", systemImage: "speaker.slash", action: toggleMute)
                    .disabled(true)
                    .accessibilityHint("Turn on voice guidance in Settings")
            }
        }
    }
}
