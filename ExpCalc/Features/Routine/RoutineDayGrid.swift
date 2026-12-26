import ExpotionDesign
import SwiftUI

/// Keep all seven days on one line when possible. Measure the actual labels
/// (including Bold Text and the wider English names) before splitting the week.
struct RoutineDayGrid: Layout {
    let spacing: CGFloat
    private let rowSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let grid = metrics(width: proposal.width, subviews: subviews)
        return CGSize(width: grid.width, height: CGFloat(grid.rows) * (grid.height + rowSpacing) - rowSpacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let grid = metrics(width: bounds.width, subviews: subviews)
        let step = (grid.width + spacing) / CGFloat(grid.columns)
        for index in subviews.indices {
            let row = index / grid.columns
            let column = index % grid.columns
            let count = min(grid.columns, subviews.count - row * grid.columns)
            let x = bounds.midX + (CGFloat(column) - CGFloat(count - 1) / 2) * step
            let y = bounds.minY + CGFloat(row) * (grid.height + rowSpacing) + grid.height / 2
            subviews[index].place(at: CGPoint(x: x, y: y), anchor: .center,
                                  proposal: ProposedViewSize(width: step - spacing, height: grid.height))
        }
    }

    private func metrics(width: CGFloat?, subviews: Subviews) -> (width: CGFloat, height: CGFloat, columns: Int, rows: Int) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let cell = max(ExpCalcStyle.minimumTapSize, sizes.map(\.width).max() ?? 0)
        let height = max(ExpCalcStyle.minimumTapSize, sizes.map(\.height).max() ?? 0)
        let count = max(1, subviews.count)
        let ideal = CGFloat(count) * (cell + spacing) - spacing
        let available = width.flatMap { $0.isFinite ? max(cell, $0) : nil } ?? ideal
        let capacity = Int((min(available, ideal) + spacing) / (cell + spacing))
        let columns = available >= ideal ? count : max(1, min((count + 1) / 2, capacity))
        return (available, height, columns, (count + columns - 1) / columns)
    }
}

extension View {
    func routineDaySelection(_ selected: Bool, background: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return self
            .padding(.horizontal, 4)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: ExpCalcStyle.minimumTapSize)
            .background(selected ? ExpCalcStyle.green.opacity(0.12) : background, in: shape)
            .overlay { if selected { shape.strokeBorder(ExpCalcStyle.green, lineWidth: 2) } }
            .contentShape(Rectangle())
    }
}
