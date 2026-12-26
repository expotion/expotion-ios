import ExpotionDesign
import SwiftUI

func weightValue(_ weight: Double, signed: Bool = false) -> String {
    let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
    return weight.formatted(signed ? format.sign(strategy: .always()) : format) + L(" кг")
}

let weightCanvas = Color(uiColor: .systemGroupedBackground)

extension View {
    func weightCard(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
}

struct DashboardEditorHeading: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).expFont(.title2, weight: .semibold).accessibilityAddTraits(.isHeader)
            Text(subtitle).expFont(.subheadline).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct DashboardNumberField<Field: View>: View {
    let label: String
    let unit: String
    @ViewBuilder let field: () -> Field

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).expFont(.subheadline, weight: .medium).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            HStack {
                field().expFont(.body, weight: .semibold).monospacedDigit()
                Text(unit).fixedSize().foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .expInputSurface()
        }
    }
}

extension View {
    func dashboardEditorLayout() -> some View {
        self.frame(maxWidth: 480)
            .padding(20)
            .frame(maxWidth: .infinity)
    }
}
