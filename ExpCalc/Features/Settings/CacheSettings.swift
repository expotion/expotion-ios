import ExpotionDesign
import SwiftUI

struct CacheSettings: View {
    let api: APIClient

    @Environment(\.scenePhase) private var scenePhase
    @State private var limit: Int?
    @State private var changingLimit = false
    @State private var limitFailed = false
    private let limits = [1, 5, 10, 25, 50, 100, 0]

    @State private var bytes: Int?
    @State private var pending: Int?
    @State private var confirming = false
    @State private var clearing = false
    @State private var clearFailed = false

    private var size: String {
        guard let bytes else { return "…" }
        return bytes == 0 ? L("0 Б") : Int64(bytes).formatted(
            .byteCount(style: .file, spellsOutZero: false).locale(.autoupdatingCurrent)
        )
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 6) {
                    ExpSymbol("internaldrive.fill", size: 29, weight: .medium)
                        .foregroundStyle(ExpCalcStyle.green)
                        .frame(width: 64, height: 64)
                        .background(ExpCalcStyle.green.opacity(0.12), in: Circle())
                        .accessibilityHidden(true)
                    Text(size)
                        .expFont(.largeTitle, weight: .bold, design: .rounded)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .accessibilityIdentifier("cache.size")
                    Text(L("Кеш продуктов")).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
                .accessibilityElement(children: .combine)
            }

            Section {
                Picker(L("Максимальный размер"), selection: Binding(
                    get: { limit ?? 0 },
                    set: { value in
                        changingLimit = true
                        Task { await updateLimit(value) }
                    }
                )) {
                    ForEach(limits, id: \.self) { mb in
                        Text(mb == 0 ? L("Без ограничений") : L("%lld МБ", mb)).tag(mb * 1_000_000)
                    }
                }
                .pickerStyle(.menu)
                .disabled(limit == nil || changingLimit || clearing)
                .accessibilityIdentifier("cache.limit")
            } footer: {
                Text(L("При превышении лимита сначала удаляются старые результаты поиска, затем кешированные продукты из дневника. Записи дневника и изменения, ожидающие синхронизации, сохраняются."))
            }

            Section {
                Label(L("Продукты из поиска и дневника"), fixedSymbol: "magnifyingglass")
                    .labelStyle(.titleAndIcon)
                Button {
                    confirming = true
                } label: {
                    HStack {
                        Spacer()
                        if clearing {
                            ProgressView()
                        } else {
                            Text((bytes ?? 0) > 0 ? L("Очистить кеш · %@", size) : L("Очистить кеш"))
                                .expFont(.headline)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .disabled(changingLimit || clearing || (bytes ?? 0) == 0)
                .accessibilityIdentifier("cache.clear")
                .confirmationDialog(L("Очистить кеш продуктов?"), isPresented: $confirming, titleVisibility: .visible) {
                    Button(L("Очистить кеш"), role: .destructive) {
                        clearing = true
                        Task { await clearCache() }
                    }
                    Button(L("Отмена"), role: .cancel) {}
                } message: {
                    Text(L("Локальные копии продуктов будут удалены. Записи дневника и изменения, которые ещё не отправлены на сервер, сохранятся."))
                }
            } footer: {
                Text(L("Кеш ускоряет поиск и позволяет находить продукты без интернета. После очистки он заполнится снова при подключении к сети."))
            }

            Section {
                LabeledContent(L("Ожидают синхронизации"), value: pending.map(String.init) ?? "…")
                    .accessibilityIdentifier("cache.pending")
                if ConnectionPresenter.shared.isOffline && !ConnectionPresenter.shared.checkingSilently {
                    Button(L("Проверить подключение")) {
                        ConnectionPresenter.shared.showAgain()
                    }
                    .accessibilityIdentifier("cache.reconnect")
                }
            } footer: {
                if let pending, pending > 0 {
                    Text(L("Очистка кеша не затронет эти изменения."))
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L("Использование памяти"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task(id: scenePhase) {
            if scenePhase == .active { await refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .offlineSyncFinished)) { _ in
            Task { await refresh() }
        }
        .alert(L("Не удалось изменить лимит"), isPresented: $limitFailed) {
            Button(L("Закрыть"), role: .cancel) {}
        }
        .alert(L("Не удалось очистить кеш"), isPresented: $clearFailed) {
            Button(L("Закрыть"), role: .cancel) {}
        }
    }

    private func updateLimit(_ value: Int) async {
        defer { changingLimit = false }
        do {
            try await LocalCatalog.shared.setLimit(bytes: value, api: api)
        } catch {
            limitFailed = true
        }
        await refresh()
    }

    private func refresh() async {
        limit = await LocalCatalog.shared.limit(api: api)
        bytes = await LocalCatalog.shared.size(api: api)
        pending = await OfflineStore.shared.pendingCount(api: api)
    }

    private func clearCache() async {
        defer { clearing = false }
        do {
            try await LocalCatalog.shared.clear(api: api)
        } catch {
            clearFailed = true
        }
        await refresh()
    }
}
