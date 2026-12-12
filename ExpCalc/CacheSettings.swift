import SwiftUI

struct CacheSettings: View {
    let api: APIClient

    @Environment(\.scenePhase) private var scenePhase
    @State private var bytes: Int?
    @State private var pending: Int?
    @State private var confirming = false
    @State private var clearing = false
    @State private var clearFailed = false

    private var size: String {
        guard let bytes else { return "…" }
        return bytes == 0 ? "0 Б" : Int64(bytes).formatted(
            .byteCount(style: .file, spellsOutZero: false).locale(Locale(identifier: "ru_RU"))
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
                    Text("Кеш продуктов").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
                .accessibilityElement(children: .combine)
            }

            Section {
                Label("Продукты из поиска и дневника", fixedSymbol: "magnifyingglass")
                    .labelStyle(.titleAndIcon)
                Button {
                    confirming = true
                } label: {
                    HStack {
                        Spacer()
                        if clearing {
                            ProgressView()
                        } else {
                            Text((bytes ?? 0) > 0 ? "Очистить кеш · \(size)" : "Очистить кеш")
                                .expFont(.headline)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .disabled(clearing || (bytes ?? 0) == 0)
                .accessibilityIdentifier("cache.clear")
                .confirmationDialog("Очистить кеш продуктов?", isPresented: $confirming, titleVisibility: .visible) {
                    Button("Очистить кеш", role: .destructive) {
                        clearing = true
                        Task { await clearCache() }
                    }
                    Button("Отмена", role: .cancel) {}
                } message: {
                    Text("Локальные копии продуктов будут удалены. Записи дневника и изменения, которые ещё не отправлены на сервер, сохранятся.")
                }
            } footer: {
                Text("Кеш ускоряет поиск и позволяет находить продукты без интернета. После очистки он заполнится снова при подключении к сети.")
            }

            Section {
                LabeledContent("Ожидают синхронизации", value: pending.map(String.init) ?? "…")
                    .accessibilityIdentifier("cache.pending")
                if ConnectionPresenter.shared.isOffline {
                    Button("Проверить подключение") {
                        ConnectionPresenter.shared.showAgain()
                    }
                    .accessibilityIdentifier("cache.reconnect")
                }
            } footer: {
                if let pending, pending > 0 {
                    Text("Очистка кеша не затронет эти изменения.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Использование памяти")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task(id: scenePhase) {
            if scenePhase == .active { await refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .offlineSyncFinished)) { _ in
            Task { await refresh() }
        }
        .alert("Не удалось очистить кеш", isPresented: $clearFailed) {
            Button("Закрыть", role: .cancel) {}
        }
    }

    private func refresh() async {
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
