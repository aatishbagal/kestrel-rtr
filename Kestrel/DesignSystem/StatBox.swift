import SwiftUI

struct BentoGrid {
    static let spacing: CGFloat = 12
    static let columns = 3

    let unit: CGFloat

    init(width: CGFloat) {
        unit = max((width - Self.spacing * CGFloat(Self.columns - 1)) / CGFloat(Self.columns), 0)
    }

    func span(_ count: Int) -> CGFloat {
        unit * CGFloat(count) + Self.spacing * CGFloat(count - 1)
    }

    var half: CGFloat {
        (unit - Self.spacing) / 2
    }
}

struct StatBox: View {
    let title: String
    let value: String
    var unit: String?
    var caption: String?
    var glow: UnitPoint?
    var numberSize: CGFloat = 44

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    number
                    unitText
                }
                VStack(alignment: .leading, spacing: 0) {
                    number
                    unitText
                }
            }
            Spacer(minLength: 4)
            Text(title)
                .font(.kestrelCaption)
                .foregroundStyle(Color.boneSecondary)
            if let caption {
                Text(caption)
                    .font(.kestrelCaption)
                    .foregroundStyle(Color.boneSecondary)
                    .multilineTextAlignment(.leading)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .kestrelBox(glow: glow, padding: 14)
        .accessibilityElement(children: .combine)
    }

    private var number: some View {
        Text(value)
            .font(.kestrelBoxNumber(size: numberSize))
            .lineLimit(1)
            .minimumScaleFactor(0.35)
            .contentTransition(.numericText())
    }

    @ViewBuilder
    private var unitText: some View {
        if let unit {
            Text(unit)
                .font(.kestrelMeta)
                .foregroundStyle(Color.boneSecondary)
        }
    }
}

struct CompactStatBox<Value: View>: View {
    let title: String
    var numberSize: CGFloat = 22
    @ViewBuilder let value: Value

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.kestrelCaption)
                .foregroundStyle(Color.boneSecondary)
            Spacer(minLength: 8)
            value
                .font(.kestrelBoxNumber(size: numberSize))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxHeight: .infinity)
        .kestrelBox(padding: 14)
        .accessibilityElement(children: .combine)
    }
}
