import ExpotionDesign
import SwiftUI

struct EditFoodEntryView: View {
    @Environment(RecordDeletionUndo.self) private var deletionUndo
    let api: APIClient
    let entry: Entry
    let onSaved: () -> Void
    let onDeleted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var replacement: Product?
    @State private var portion: SearchPortion?
    @State private var choosingProduct = false

    private var product: Product { replacement ?? entry.product }

    private var diary: PortionDiary { PortionDiary(api: api, day: entry.date, excludedEntryID: entry.id) }

    var body: some View {
        NavigationStack {
            FoodAmountForm(
                product: product,
                title: L("Изменить порцию"),
                buttonTitle: L("Сохранить"),
                initialGrams: entry.grams,
                searchPortion: portion,
                initialMeal: entry.resolvedMeal ?? .breakfast,
                onCopy: { replacement = $0 },
                diary: diary,
                onBack: { choosingProduct = true },
                onClose: { dismiss() },
                onDelete: {
                    deletionUndo.schedule(.meal(entry.id), title: L("Запись питания удалена")) {
                        try await diary.remove(entry)
                        onDeleted()
                    }
                    dismiss()
                }
            ) { product, grams, meal in
                try await diary.update(entry, product: product, grams: grams, meal: meal)
                onSaved()
                dismiss()
            }
            .id(portion)
        }
        .sheet(isPresented: $choosingProduct) {
            AddFoodView(api: api, day: entry.date, onProductSelected: { replacement = $0; portion = $1 }, onSaved: {})
                .presentationBackground(ExpCalcStyle.canvas)
        }
    }
}
