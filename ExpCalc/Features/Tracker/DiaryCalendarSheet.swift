import ExpotionDesign
import SwiftUI

struct DiaryCalendarSheet: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var day: Date
    let close: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(L("Дата")).expFont(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                ExpIconButton(title: L("Закрыть календарь"), icon: "xmark", action: close)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)

            ScrollView {
                DatePicker(L("Дата"), selection: $day, in: ...Date.now, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .environment(\.locale, Locale.current)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("diary.datePicker")
            }
            .scrollBounceBehavior(.basedOnSize)
            .padding(.horizontal, 20)

            Button(L("Сегодня")) { day = .now; close() }
                .buttonStyle(.glass)
                .tint(.primary)
                .padding(.bottom, 16)
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(510), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
    }
}
