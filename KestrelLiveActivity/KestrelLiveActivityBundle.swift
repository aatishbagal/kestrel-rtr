import SwiftUI
import WidgetKit

@main
struct KestrelLiveActivityBundle: WidgetBundle {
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
