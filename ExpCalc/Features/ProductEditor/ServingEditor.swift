import ExpotionDesign
import SwiftUI

struct ServingEditor: View {
    @Binding var form: ProductEditorForm
    @FocusState.Binding var focusedField: ProductEditorView.EditorField?
    @Environment(\.expUsesLargeLayout) private var large

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !form.servings.isEmpty {
                Text(L("Вес одной единицы"))
                    .expFont(.subheadline, weight: .medium).foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(form.servings) { field in
                let key = field.id
                let title = field.title
                if field.customName != nil {
                    TextField(L("Название порции"), text: Binding(
                        get: { form.servings.first { $0.id == key }?.customName ?? "" },
                        set: { text in
                            form.updateServingName(id: key, text: text)
                        }
                    ), axis: large ? .vertical : .horizontal)
                    .focused($focusedField, equals: .servingName(key))
                    .accessibilityLabel(L("Название порции"))
                    .id(ProductEditorView.EditorField.servingName(key))
                    .accessibilityIdentifier("newProduct.servingName")
                    .expInputSurface()
                }
                HStack(spacing: 8) {
                    let layout = large
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                        : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        Text(field.customName == nil ? title : L("Вес")).expFont(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityHidden(true)
                        HStack(spacing: 6) {
                            TextField(L("Вес"), text: Binding(
                                get: { form.servings.first { $0.id == key }?.grams ?? "" },
                                set: { text in
                                    guard let index = form.servings.firstIndex(where: { $0.id == key }) else { return }
                                    form.servings[index].grams = text
                                }
                            ), prompt: Text("0"))
                                .keyboardType(.decimalPad)
                                .monospacedDigit()
                                .multilineTextAlignment(.trailing)
                                .focused($focusedField, equals: .serving(key))
                                .id(ProductEditorView.EditorField.serving(key))
                                .accessibilityLabel(L("Вес в граммах · %@", title))
                                .accessibilityIdentifier(field.customName == nil ? "newProduct.serving.\(key)" : "newProduct.customWeight")
                            Text(L("г")).foregroundStyle(.secondary).accessibilityHidden(true)
                        }
                        .frame(minWidth: 84)
                    }
                    .expInputSurface()
                    Button(role: .destructive) {
                        if focusedField == .serving(key) || focusedField == .servingName(key) { focusedField = nil }
                        form.servings.removeAll { $0.id == key }
                    } label: {
                        ExpSymbol("minus.circle", size: 20)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red)
                    .accessibilityLabel(L("Удалить · %@", title))
                }
                if field.weight == nil && !field.grams.isEmpty {
                    Text(L("Укажи вес больше 0 и до 100 000 г."))
                        .expFont(.footnote).foregroundStyle(.red)
                }
            }
            if form.hasDuplicateUnit {
                Text(L("Такое название порции уже есть.")).expFont(.footnote).foregroundStyle(.red)
            }
            if form.servings.count < ServingField.keys.count {
                Menu {
                    Button(L("Своё название порции")) {
                        let key = UUID().uuidString
                        form.servings.append(ServingField(id: key, customName: ""))
                        focusedField = .servingName(key)
                    }
                    Divider()
                    ForEach(ServingField.keys, id: \.self) { key in
                        if !form.servings.contains(where: { $0.id == key }) {
                            let field = ServingField(id: key)
                            Button(field.title) {
                                form.servings.append(field)
                                focusedField = .serving(key)
                            }
                        }
                    }
                } label: {
                    Label(L("Создать порцию"), fixedSymbol: "plus")
                        .foodActionLabel(minHeight: 29)
                }
                .foodSecondaryAction()
                .tint(.primary)
                .menuOrder(.fixed)
                .accessibilityIdentifier("newProduct.addServing")
            }
        }
    }
}
