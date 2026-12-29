import RideActivity
import SwiftUI
import WidgetKit

@main
struct KestrelLiveActivityBundle: WidgetBundle {
    init() {
        CurrentTypeface.shared.source = { SharedTypeface.load() }
    }

    var body: some Widget {
        RideLiveActivity()
        HomeWidget()
        ParkedLockWidget()
        SortieLockWidget()
        DirectionsLockWidget()
        InlineLockWidget()
        GoHomeControl()
        SortieControl()
        ParkedBikeControl()
        PinHereControl()
    }
}
