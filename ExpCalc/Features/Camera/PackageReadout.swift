import ExpotionDesign
import SwiftUI

struct PackageReadout: View {
    @Environment(\.featureAccess) private var features
    let scan: PackageScan
    let apply: (LabelNutrition) -> Void
    let selectName: ((String) -> Void)?

    var body: some View {
        let values = scan.nutrition
        Group {
            if features.products && values.hasValues {
                Button { apply(values) } label: {
                    VStack(spacing: 5) {
                        HStack(spacing: 12) {
                            value(L("ккал"), values.calories)
                            value(L("Б"), values.protein)
                            value(L("Ж"), values.fat)
                            value(L("У"), values.carbs)
                        }
                        Label(L("Заполнить на 100 г"), fixedSymbol: "checkmark", size: 12)
                            .font(.caption.weight(.medium))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("camera.applyNutrition")
            } else if let selectName, let first = scan.names.first {
                Menu {
                    ForEach(Array(scan.names.enumerated()), id: \.offset) { _, name in
                        Button(name) { selectName(name) }
                    }
                } label: {
                    Label(first, fixedSymbol: "text.viewfinder")
                        .lineLimit(1)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                } primaryAction: { selectName(first) }
                .accessibilityIdentifier("camera.readName")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .glassEffect(.regular.tint(.black.opacity(0.65)).interactive(), in: .rect(cornerRadius: 20))
        .environment(\.colorScheme, .dark)
    }

    private func value(_ label: String, _ amount: Double?) -> some View {
        VStack(spacing: 1) {
            Text(amount.map { diaryNumber($0, digits: 0...2) } ?? "—")
                .font(.headline.monospacedDigit())
                .foregroundStyle(amount == nil ? Color.secondary : Color.mint)
                .contentTransition(.numericText())
                .animation(.easeOut(duration: 0.18), value: amount)
            Text(label).font(.caption2.weight(.medium))
        }
        .lineLimit(1).minimumScaleFactor(0.7)
    }
}
