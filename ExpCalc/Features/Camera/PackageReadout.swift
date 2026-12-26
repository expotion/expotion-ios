import ExpotionDesign
import SwiftUI

struct PackageReadout: View {
    @Environment(\.featureAccess) private var features
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let scan: PackageScan
    let apply: (LabelNutrition) -> Void
    let selectName: ((String) -> Void)?

    var body: some View {
        let values = scan.nutrition
        Group {
            if features.products && values.hasValues {
                Button { apply(values) } label: {
                    VStack(spacing: 5) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) {
                                value(L("ккал"), values.calories)
                                value(L("Б"), values.protein)
                                value(L("Ж"), values.fat)
                                value(L("У"), values.carbs)
                            }
                            Grid(horizontalSpacing: 18, verticalSpacing: 8) {
                                GridRow {
                                    value(L("ккал"), values.calories)
                                    value(L("Б"), values.protein)
                                }
                                GridRow {
                                    value(L("Ж"), values.fat)
                                    value(L("У"), values.carbs)
                                }
                            }
                            VStack(spacing: 8) {
                                value(L("ккал"), values.calories)
                                value(L("Белки"), values.protein)
                                value(L("Жиры"), values.fat)
                                value(L("Углеводы"), values.carbs)
                            }
                        }
                        Label(L("Заполнить на 100 г"), fixedSymbol: "checkmark", size: 12)
                            .font(.caption.weight(.medium))
                            .multilineTextAlignment(.center)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(L("Заполнить на 100 г"))
                .accessibilityValue(nutritionDescription(values))
                .accessibilityIdentifier("camera.applyNutrition")
            } else if let selectName, let first = scan.names.first {
                Menu {
                    ForEach(Array(scan.names.enumerated()), id: \.offset) { _, name in
                        Button(name) { selectName(name) }
                    }
                } label: {
                    Label(first, fixedSymbol: "text.viewfinder")
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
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
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: amount)
            Text(label).font(.caption2.weight(.medium))
        }
    }

    private func nutritionDescription(_ values: LabelNutrition) -> String {
        let fields = [(L("Калории"), values.calories), (L("Белки"), values.protein),
                      (L("Жиры"), values.fat), (L("Углеводы"), values.carbs)]
        return fields.compactMap { name, amount in
            amount.map { "\(name) \(diaryNumber($0, digits: 0...2))" }
        }.joined(separator: ", ")
    }
}
