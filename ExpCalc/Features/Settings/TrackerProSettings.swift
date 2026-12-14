import ExpotionDesign
import SwiftUI

struct TrackerProSettings: View {
    @Environment(AccountSettings.self) private var account
    @Environment(\.featureAccess) private var features
    @State private var telegram = ""
    @FocusState private var editing: Bool

    private var username: String {
        let value = telegram.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.hasPrefix("@") ? String(value.dropFirst()) : value
    }

    private var valid: Bool {
        username.isEmpty || username.wholeMatch(of: /[a-zA-Z0-9_]{5,32}/) != nil
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Label(account.info?.telegramVerified == true ? "Все функции доступны" :
                            (features.fullAccess ? "Месяц полного доступа" : "Базовый доступ"),
                          systemImage: "paperplane.circle.fill")
                        .expFont(.headline)
                        .foregroundStyle(ExpCalcStyle.green)
                    if account.info?.telegramVerified != true {
                        Text("Чтобы пользоваться всеми функциями, бесплатно вступите в группу Expotion в Telegram.")
                        if features.fullAccess {
                            if let date = features.expiresAt {
                                Text("Без подтверждения участия с \(date.formatted(date: .long, time: .omitted)) останутся только дневник и классический поиск.")
                            } else {
                                Text("Через месяц без подтверждения участия останутся только дневник и классический поиск.")
                            }
                        } else {
                            Text("Сейчас доступны дневник и классический поиск.")
                        }
                    }
                }
                .expFont(.subheadline)
                .padding(.vertical, 6)
                Link(destination: URL(string: "https://t.me/expotion")!) {
                    Label("Вступить в группу Expotion", systemImage: "arrow.up.right.circle")
                }
                HStack {
                    Text("@").foregroundStyle(.secondary)
                    TextField("Имя в Telegram", text: $telegram)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .keyboardType(.asciiCapable).focused($editing)
                        .accessibilityIdentifier("feature.telegram")
                    if username != (account.info?.telegramUsername ?? "") {
                        Button("Сохранить") {
                            editing = false
                            Task { await account.save(.telegram(username.isEmpty ? nil : username)) }
                        }
                        .buttonStyle(.borderless)
                        .disabled(!valid || account.saving || account.info == nil)
                    }
                }
                if !valid {
                    Text("От 5 до 32 символов. Используйте латинские буквы, цифры и подчёркивание.").expFont(.footnote)
                }
                if account.unavailable {
                    Button("Повторить загрузку профиля") { Task { await account.refresh() } }
                }
            } footer: {
                if account.info?.telegramVerified != true {
                    Text("Бот пока не проверяет участие. Имя можно сохранить заранее.")
                }
            }

            Section("Поиск") {
                choice("Классический", false)
                choice("Расширенный", true)
            }
            Section("Интерфейс") {
                Toggle("Верхнее меню эксперта", isOn: binding(\.expert))
                    .accessibilityIdentifier("tracker.proMode")
            }.disabled(!features.fullAccess)
            Section("Дневник") {
                option("Вес", "scalemass", "weight", \.weight)
                option("Рутина", "checklist", "routine", \.routine)
                option("Распознавание голоса", "mic", "voice", \.voice)
                option("Сканер штрихкода", "barcode.viewfinder", "barcode", \.barcode)
                option("Блюда", "book.closed", "recipes", \.recipes)
                option("Свои продукты", "carrot", "products", \.products)
            }.disabled(!features.fullAccess)
        }
        .tint(ExpCalcStyle.green)
        .navigationTitle("Функции")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .onChange(of: account.info?.telegramUsername, initial: true) { _, name in
            if !editing { telegram = name ?? "" }
        }
    }

    private func binding(_ key: WritableKeyPath<FeatureAccess, Bool>) -> Binding<Bool> {
        Binding(get: { features[keyPath: key] }, set: { account.set(key, $0) })
    }

    private func option(_ title: String, _ symbol: String, _ id: String,
                        _ key: WritableKeyPath<FeatureAccess, Bool>) -> some View {
        Toggle(isOn: binding(key)) {
            Label(title, systemImage: symbol)
        }
        .accessibilityIdentifier("feature." + id)
    }

    private func choice(_ name: String, _ advanced: Bool) -> some View {
        Button {
            account.set(\.advancedSearch, advanced)
        } label: {
            HStack {
                Text(name).foregroundStyle(.primary)
                Spacer()
                if features.advancedSearch == advanced { Image(systemName: "checkmark").fontWeight(.semibold) }
            }
        }
        .accessibilityAddTraits(features.advancedSearch == advanced ? .isSelected : [])
        .disabled(!features.fullAccess && advanced)
    }
}
