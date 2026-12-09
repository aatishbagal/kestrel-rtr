import RideActivity
import SwiftUI
import WidgetKit

enum RideActivityPreviewData {
    static let samples = RideActivitySamples.all()
    static let attributes = samples[0].attributes

    static func state(_ id: String) -> RideActivityState {
        samples.first { $0.id == id }?.state ?? samples[0].state
    }
}

#Preview("Lock screen", as: .content, using: RideActivityPreviewData.attributes) {
    RideLiveActivity()
} contentStates: {
    RideActivityPreviewData.state("ridingConnected")
    RideActivityPreviewData.state("ridingDisconnected")
    RideActivityPreviewData.state("navigatingFar")
    RideActivityPreviewData.state("navigatingNear")
    RideActivityPreviewData.state("navigatingLongStreet")
    RideActivityPreviewData.state("offRoute")
    RideActivityPreviewData.state("rerouting")
    RideActivityPreviewData.state("arrived")
    RideActivityPreviewData.state("confirmEndRide")
    RideActivityPreviewData.state("confirmShortRide")
    RideActivityPreviewData.state("confirmEndNavigation")
    RideActivityPreviewData.state("ended")
}

#Preview("Island compact", as: .dynamicIsland(.compact), using: RideActivityPreviewData.attributes) {
    RideLiveActivity()
} contentStates: {
    RideActivityPreviewData.state("ridingConnected")
    RideActivityPreviewData.state("ridingDisconnected")
    RideActivityPreviewData.state("navigatingFar")
    RideActivityPreviewData.state("navigatingNear")
    RideActivityPreviewData.state("navigatingLongStreet")
    RideActivityPreviewData.state("offRoute")
    RideActivityPreviewData.state("rerouting")
    RideActivityPreviewData.state("arrived")
    RideActivityPreviewData.state("confirmEndRide")
    RideActivityPreviewData.state("confirmShortRide")
    RideActivityPreviewData.state("confirmEndNavigation")
    RideActivityPreviewData.state("ended")
}

#Preview("Island expanded", as: .dynamicIsland(.expanded), using: RideActivityPreviewData.attributes) {
    RideLiveActivity()
} contentStates: {
    RideActivityPreviewData.state("ridingConnected")
    RideActivityPreviewData.state("ridingDisconnected")
    RideActivityPreviewData.state("navigatingFar")
    RideActivityPreviewData.state("navigatingNear")
    RideActivityPreviewData.state("navigatingLongStreet")
    RideActivityPreviewData.state("offRoute")
    RideActivityPreviewData.state("rerouting")
    RideActivityPreviewData.state("arrived")
    RideActivityPreviewData.state("confirmEndRide")
    RideActivityPreviewData.state("confirmShortRide")
    RideActivityPreviewData.state("confirmEndNavigation")
    RideActivityPreviewData.state("ended")
}

#Preview("Island minimal", as: .dynamicIsland(.minimal), using: RideActivityPreviewData.attributes) {
    RideLiveActivity()
} contentStates: {
    RideActivityPreviewData.state("ridingConnected")
    RideActivityPreviewData.state("ridingDisconnected")
    RideActivityPreviewData.state("navigatingFar")
    RideActivityPreviewData.state("navigatingNear")
    RideActivityPreviewData.state("navigatingLongStreet")
    RideActivityPreviewData.state("offRoute")
    RideActivityPreviewData.state("rerouting")
    RideActivityPreviewData.state("arrived")
    RideActivityPreviewData.state("confirmEndRide")
    RideActivityPreviewData.state("confirmShortRide")
    RideActivityPreviewData.state("confirmEndNavigation")
    RideActivityPreviewData.state("ended")
}

private struct LockScreenGallery: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(RideActivityPreviewData.samples) { sample in
                    LockScreenView(attributes: sample.attributes, state: sample.state)
                        .background(sample.state.pendingEnd == nil ? Color.box : Color.bone, in: RoundedRectangle(cornerRadius: KestrelRadius.box, style: .continuous))
                }
            }
            .padding(16)
        }
    }
}

#Preview("Lock screen, accessibility text") {
    LockScreenGallery()
        .environment(\.dynamicTypeSize, .accessibility2)
        .preferredColorScheme(.dark)
}

#Preview("Lock screen, light") {
    LockScreenGallery()
        .preferredColorScheme(.light)
}
