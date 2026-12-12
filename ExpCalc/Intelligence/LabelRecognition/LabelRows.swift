import Foundation

nonisolated enum LabelRows {
    struct Cell {
        let box: CGRect
        let text: String
        let confidence: Float
    }

    private static let verticalTolerance: CGFloat = 0.55
    // Vision may assign low confidence to a short cell like “5 г”.
    // PackageScan separately requires two matching readings.
    private static let numberConfidence: Float = 0.2
    private static let textConfidence: Float = 0.4

    static func assemble(_ cells: [Cell]) -> [String] {
        var rows: [[(box: CGRect, text: String)]] = []
        for cell in cells.sorted(by: { $0.box.midY > $1.box.midY }) {
            let text = cell.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let minimum = text.contains(where: \.isNumber) ? numberConfidence : textConfidence
            guard !text.isEmpty, cell.confidence >= minimum else { continue }
            let box = cell.box
            if let first = rows.last?.first?.box,
               abs(first.midY - box.midY) <= min(first.height, box.height) * verticalTolerance {
                rows[rows.count - 1].append((box, text))
            } else {
                rows.append([(box, text)])
            }
        }
        return rows.map { row in
            row.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ")
        }
    }
}
