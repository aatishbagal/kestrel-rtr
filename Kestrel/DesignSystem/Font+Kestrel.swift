import CoreText
import Observation
import RideActivity
import SwiftUI
import UIKit

// The typeface the display fonts use now. Views that use one are drawn again when it changes.
@MainActor
@Observable
final class CurrentTypeface {
    static let shared = CurrentTypeface()

    var typeface = DisplayTypeface.system
    // The widgets extension can outlive a change made in the app, so it reads the app group each time.
    @ObservationIgnored var source: (() -> DisplayTypeface)?

    var value: DisplayTypeface {
        source?() ?? typeface
    }
}

@MainActor
extension Font {
    static var kestrelHeroNumber: Font { kestrelDisplay(size: 84, relativeTo: .largeTitle) }
    static var kestrelScreenTitle: Font { kestrelDisplay(size: 28, relativeTo: .largeTitle) }
    static var kestrelDetailTitle: Font { kestrelDisplay(size: 20, relativeTo: .title2) }

    static func kestrelBoxNumber(size: CGFloat = 32) -> Font {
        kestrelDisplay(size: min(max(size, 22), 44), relativeTo: .title)
    }

    static func kestrelTileNumber(size: CGFloat = 17) -> Font {
        kestrelDisplay(size: min(max(size, 15), 20), relativeTo: .headline)
    }

    static let kestrelLabel = Font.body
    static let kestrelLabelEmphasized = Font.body.weight(.semibold)
    static let kestrelSecondaryLabel = Font.subheadline
    static let kestrelMeta = Font.footnote
    static let kestrelCaption = Font.caption

    private static let panchangName = "Panchang-Semibold"

    static let isPanchangAvailable: Bool = {
        let fontURLs = ["otf", "ttf"].flatMap { Bundle.main.urls(forResourcesWithExtension: $0, subdirectory: nil) ?? [] }
        if !fontURLs.isEmpty {
            CTFontManagerRegisterFontURLs(fontURLs as CFArray, .process, true, nil)
        }
        return UIFont(name: panchangName, size: 12) != nil
    }()

    static func kestrelDisplay(size: CGFloat, relativeTo textStyle: Font.TextStyle) -> Font {
        if CurrentTypeface.shared.value == .panchang, isPanchangAvailable {
            .custom(panchangName, size: size, relativeTo: textStyle)
        } else {
            .system(size: size, weight: .semibold).width(.expanded)
        }
    }
}
