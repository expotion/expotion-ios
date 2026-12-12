import SwiftUI

struct TrackerAddChooser: View {
    let select: (TrackerQuickAction) -> Void
    let search: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Добавить")
                        .expFont(.caption, weight: .semibold)
                        .foregroundStyle(.secondary)
                    Text("Что записываем?")
                        .expFont(.title2, weight: .semibold)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer()
                ExpIconButton(title: "Закрыть", icon: "xmark", action: close)
            }

            HStack(spacing: 10) {
                ExpPrimaryButton(title: "Добавить приём", icon: "plus", action: search)
                    .accessibilityIdentifier("tracker.addProduct")
                ExpIconButton(title: "Штрихкод", icon: "barcode.viewfinder", size: ExpCalcStyle.addButtonSize) {
                    select(.barcode)
                }
                .accessibilityIdentifier("tracker.addBarcode")
            }

            ScrollView {
                VStack(spacing: 10) {
                    option("Вес", "Запись веса на сегодня", "scalemass") { select(.weight) }
                    option("Новое блюдо", "Ингредиенты, общий вес и КБЖУ", "book.closed") { select(.recipe) }
                    option("Новый продукт", "Имя, бренд, КБЖУ на 100 г", "carrot") { select(.product) }
                    option("Голосом", "Расскажи, что съел — ИИ разберёт", "mic") { select(.voice) }
                }
                .padding(.bottom, 8)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func option(_ title: String, _ subtitle: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title3)
                    .frame(width: 48, height: 48)
                    .foregroundStyle(.white)
                    .background(ExpCalcStyle.greenGradient, in: .rect(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).expFont(.headline).foregroundStyle(.primary)
                    Text(subtitle).expFont(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 3)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .background(ExpCalcStyle.surface, in: .rect(cornerRadius: ExpCalcStyle.smallCardRadius))
            .contentShape(.rect(cornerRadius: ExpCalcStyle.smallCardRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(subtitle)
    }
}
