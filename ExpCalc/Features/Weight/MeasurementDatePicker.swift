import ExpotionDesign
import SwiftUI

/// Leave all of the row width to the system control when its label grows.
struct MeasurementDatePicker: View {
    private let title: String
    private let picker: DatePicker<Text>
    @Environment(\.dynamicTypeSize) private var textSize

    init(_ title: String, selection: Binding<Date>, in range: PartialRangeThrough<Date>? = nil,
         displayedComponents: DatePickerComponents) {
        self.title = title
        if let range {
            picker = DatePicker(title, selection: selection, in: range, displayedComponents: displayedComponents)
        } else {
            picker = DatePicker(title, selection: selection, displayedComponents: displayedComponents)
        }
    }

    var body: some View {
        if textSize >= .xLarge {
            VStack(alignment: .leading, spacing: 7) {
                Text(title)
                    .expFont(.subheadline, weight: .medium)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    picker.labelsHidden().fixedSize()
                    // Compact UIDatePicker has an intrinsic single-line width, even in a scroll view.
                    picker.labelsHidden().dynamicTypeSize(...DynamicTypeSize.xxxLarge).fixedSize()
                    picker.labelsHidden().dynamicTypeSize(...DynamicTypeSize.large)
                }
                .accessibilityLabel(title)
            }
        } else {
            picker
        }
    }
}
