import CoreGraphics
import Testing
@testable import Kestrel

@Suite struct RideViewLayoutTests {
    // Heights inside the safe area: iPhone SE 647, iPhone 17e 763, iPhone 18 Pro 781, Pro Max 860.
    @Test(arguments: [(647.0, true), (763, false), (781, false), (860, false)])
    func onlyShortPhonesAreCompact(height: Double, isCompact: Bool) {
        let layout = RideViewLayout(height: height, isConfirmingEnd: false)
        #expect(layout.isCompact == isCompact)
        #expect(layout.showsEngineBoxes)
    }

    @Test(arguments: [(647.0, false), (763, false), (781, false), (860, true)])
    func engineBoxesMakeRoomForTheConfirmation(height: Double, showsEngineBoxes: Bool) {
        let layout = RideViewLayout(height: height, isConfirmingEnd: true)
        #expect(layout.showsEngineBoxes == showsEngineBoxes)
        #expect(layout.showsClusterBoxes == !layout.isCompact)
    }
}
