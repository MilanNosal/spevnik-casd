import SwiftUI

struct HFlow: Layout {

    init(
        horizontalSpacing: Double = .zero,
        verticalSpacing: Double = .zero,
        rowLimit: (Int, reservesSpace: Bool)? = nil
    ) {
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
        self.rowLimit = rowLimit.map { (max(1, $0.0), $0.reservesSpace) }
    }

    let horizontalSpacing: Double
    let verticalSpacing: Double
    /// - Precondition: Apply `clipped()` on `HFlow` with non-nil `rowLimit`.
    /// With `reservesSpace`, missing rows are reserved at the height of the tallest measured row.
    let rowLimit: (Int, reservesSpace: Bool)?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 0

        let rows = generateRows(maxWidth, proposal, subviews)
        var heights = rows.map { $0.maxHeight(proposal) }
        if let rowLimit {
            heights = Array(heights.prefix(rowLimit.0))
            if rowLimit.reservesSpace, heights.count < rowLimit.0, let template = heights.max() {
                heights.append(contentsOf: Array(repeating: template, count: rowLimit.0 - heights.count))
            }
        }
        let totalHeight = heights.reduce(0, +) + verticalSpacing * Double(max(0, heights.count - 1))

        return CGSize(width: maxWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var origin = CGPoint(x: bounds.origin.x, y: bounds.origin.y)

        let maxWidth = bounds.width
        let rows = generateRows(maxWidth, proposal, subviews)
        let lastRowIndex = rowLimit.map { $0.0 - 1 } ?? rows.count - 1

        for (index, row) in rows.enumerated() {

            origin.x = bounds.minX

            for view in row {
                let viewSize = view.sizeThatFits(proposal)
                let viewOrigin = CGPoint(
                    x: origin.x,
                    y: origin.y + (row.maxHeight(proposal) - viewSize.height) / 2  // Center vertical alignment within a row.
                )
                view.place(at: viewOrigin, proposal: proposal)
                origin.x += (viewSize.width + horizontalSpacing)
            }

            origin.y += (row.maxHeight(proposal) + (index == lastRowIndex ? 0 : verticalSpacing))
        }
    }

    private func generateRows(_ maxWidth: CGFloat, _ proposal: ProposedViewSize, _ subviews: Subviews)
        -> [[LayoutSubviews.Element]]
    {
        var row: [LayoutSubviews.Element] = []
        var rows: [[LayoutSubviews.Element]] = []
        var origin = CGRect.zero.origin

        for view in subviews {
            let viewSize = view.sizeThatFits(proposal)
            let totalWidth = origin.x + viewSize.width

            if totalWidth > maxWidth, !row.isEmpty {
                rows.append(row)
                row.removeAll()
                origin.x = 0
            }

            row.append(view)
            origin.x += (viewSize.width + horizontalSpacing)
        }

        if !row.isEmpty {
            rows.append(row)
        }

        return rows
    }
}

extension Array where Element == LayoutSubviews.Element {
    fileprivate func maxHeight(_ proposal: ProposedViewSize) -> CGFloat {
        return self.compactMap { view in
            return view.sizeThatFits(proposal).height

        }.max() ?? 0
    }
}

#Preview {

    HFlow(horizontalSpacing: 10, verticalSpacing: 10) {

        Color.yellow.frame(width: 100, height: 100)
            .border(.red)

        Color.mint.frame(width: 250, height: 90)
            .border(.red)

        Text("Foo bar baz")
            .border(.red)

        Circle().frame(height: 80)
            .border(.red)

        Image(systemName: "checkmark").font(.largeTitle)
            .border(.red)

        Circle().frame(height: 80)
            .border(.red)

        Circle().frame(height: 80)
            .border(.red)

        Circle().frame(height: 80)
            .border(.red)
    }
    .frame(width: 360)
    .border(.red)
}
