import SwiftUI

// Boxes in one column on a narrow screen and in two where each still gets enough room, such as in landscape. The
// room a box needs grows with the text size, so large text goes back to one column. Boxes side by side are offered
// the same height.
struct AdaptiveBoxes<Content: View>: View {
    @ViewBuilder let content: Content

    @ScaledMetric(relativeTo: .body) private var minimumWidth = AdaptiveColumns.minimumWidth

    var body: some View {
        AdaptiveColumns(minimumWidth: minimumWidth, spacing: BentoGrid.spacing) {
            content
        }
    }
}

struct AdaptiveColumns: Layout {
    static let minimumWidth: CGFloat = 300
    static let maximumColumns = 2

    var minimumWidth = Self.minimumWidth
    let spacing: CGFloat

    func columnCount(width: CGFloat) -> Int {
        min(max(Int((width + spacing) / (minimumWidth + spacing)), 1), Self.maximumColumns)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: minimumWidth, height: 0)).width
        let heights = rowHeights(width: width, subviews: subviews)
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(heights.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columns = columnCount(width: bounds.width)
        let columnWidth = columnWidth(width: bounds.width)
        var y = bounds.minY
        for (row, height) in rowHeights(width: bounds.width, subviews: subviews).enumerated() {
            for column in 0..<columns where row * columns + column < subviews.count {
                subviews[row * columns + column].place(
                    at: CGPoint(x: bounds.minX + CGFloat(column) * (columnWidth + spacing), y: y),
                    proposal: ProposedViewSize(width: columnWidth, height: height)
                )
            }
            y += height + spacing
        }
    }

    private func columnWidth(width: CGFloat) -> CGFloat {
        let columns = CGFloat(columnCount(width: width))
        return max((width - spacing * (columns - 1)) / columns, 0)
    }

    private func rowHeights(width: CGFloat, subviews: Subviews) -> [CGFloat] {
        let columns = columnCount(width: width)
        let proposal = ProposedViewSize(width: columnWidth(width: width), height: nil)
        return stride(from: 0, to: subviews.count, by: columns).map { start in
            subviews[start..<min(start + columns, subviews.count)].map { $0.sizeThatFits(proposal).height }.max() ?? 0
        }
    }
}
