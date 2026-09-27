import CoreText
import SwiftUI
import UIKit

extension Font {
    static let kestrelHeroNumber = panchang(size: 84, relativeTo: .largeTitle)
    static let kestrelScreenTitle = panchang(size: 28, relativeTo: .largeTitle)
    static let kestrelDetailTitle = panchang(size: 20, relativeTo: .title2)

    static func kestrelBoxNumber(size: CGFloat = 32) -> Font {
        panchang(size: min(max(size, 22), 44), relativeTo: .title)
    }

    static func kestrelTileNumber(size: CGFloat = 17) -> Font {
        panchang(size: min(max(size, 15), 20), relativeTo: .headline)
    }

    static let kestrelLabel = Font.body
    static let kestrelLabelEmphasized = Font.body.weight(.semibold)
    static let kestrelSecondaryLabel = Font.subheadline
    static let kestrelMeta = Font.footnote
    static let kestrelCaption = Font.caption

    private static let panchangName = "Panchang-Semibold"

    private static let isPanchangAvailable: Bool = {
        let fontURLs = ["otf", "ttf"].flatMap { Bundle.main.urls(forResourcesWithExtension: $0, subdirectory: nil) ?? [] }
        if !fontURLs.isEmpty {
            CTFontManagerRegisterFontURLs(fontURLs as CFArray, .process, true, nil)
        }
        return UIFont(name: panchangName, size: 12) != nil
    }()

    private static func panchang(size: CGFloat, relativeTo textStyle: Font.TextStyle) -> Font {
        if isPanchangAvailable {
            .custom(panchangName, size: size, relativeTo: textStyle)
        } else {
            .system(size: size, weight: .semibold).width(.expanded)
        }
    }
}
