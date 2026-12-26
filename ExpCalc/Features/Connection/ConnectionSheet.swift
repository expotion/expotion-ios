import SwiftUI

enum ConnectionRegion: String, CaseIterable, Sendable {
    case primary, relay, kz, zrh

    var title: String {
        switch self {
        case .primary: L("Россия")
        case .relay: L("Амстердам")
        case .kz: L("Казахстан")
        case .zrh: L("Цюрих")
        }
    }

    var origins: [URL] {
        let prefix = "api-\(rawValue)"
        return APIRoutes.productionOrigins.filter {
            $0.host == "\(prefix).expotion.tech" || $0.host == "\(prefix)-cf.expotion.tech"
        }
    }

    static func needsCheck(_ error: Error) -> Bool {
        HTTPPolicy.needsCheck(error)
    }
}

struct ConnectionSheet: View {
    @State private var started = Date.now
    @State private var checking = true
    let close: () -> Void
    let recovered: @MainActor @Sendable () async -> Bool

    var body: some View {
        Group {
            if ConnectionPresenter.shared.isOffline && !ConnectionPresenter.shared.checkingSilently {
                diagnostic
            } else {
                ConnectionSuccess()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("connection.restored")
            }
        }
        .background(Color.white.ignoresSafeArea())
        .environment(\.colorScheme, .light)
        .presentationDragIndicator(.visible)
        .presentationBackground(.white)
    }

    private var diagnostic: some View {
        ScrollView {
            VStack(spacing: 0) {
                ConnectionArtwork()
                    .frame(width: 117, height: 94)
                    .accessibilityHidden(true)
                Text(L("Обнаружена проблема\nс подключением"))
                    .font(.title2.bold()).padding(.top, 12)
                Text(L("Причина может быть в вашем VPN или интернете."))
                    .foregroundStyle(.secondary).padding(.top, 9)
                VStack(spacing: 0) {
                    if APIClient.usesProductionRoutes {
                        ForEach(ConnectionRegion.allCases, id: \.self) { region in
                            if region != .primary { Divider() }
                            row(region.title, count: region.origins.count)
                        }
                    } else {
                        row("Expotion Dev", count: 1)
                    }
                }
                .padding(.horizontal, 15)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 21))
                .padding(.vertical, 18)
                Text(L("Попробуйте отключить VPN или сменить сеть с мобильной на Wi-Fi или наоборот."))
                    .fontWeight(.medium)
                Text(LocalizedStringKey(L("Если после повторного подключения проблема остаётся, обратитесь в [службу технической поддержки](https://expotion.tech/app_support).")))
                    .font(.subheadline).foregroundStyle(.secondary).tint(.green).padding(.top, 12)
            }
            .font(.callout).multilineTextAlignment(.center)
            .padding(20)
            .overlay(alignment: .topTrailing) {
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .medium))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel(L("Закрыть")).padding(16)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 4) {
                Button {
                    checking = true
                    started = .now
                } label: {
                    HStack(spacing: 6) {
                        if checking {
                            Text(L("Подключаемся…"))
                            Text(timerInterval: started...started.addingTimeInterval(Double(ConnectionCheck.seconds)))
                                .monospacedDigit().frame(width: 56)
                        } else {
                            Text(L("Повторить снова"))
                        }
                    }
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.glassProminent).tint(.green)
                .disabled(checking).padding(.top, 8)
                Button(action: close) { Text(L("Работать офлайн")).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }
                    .font(.body.weight(.medium)).tint(Color(red: 0, green: 0.48, blue: 0.24))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("connection.offline")
            }
            .padding(.horizontal, 20)
            .background(Color.white)
        }
        .task(id: started) {
            do { try await Task.sleep(for: .seconds(ConnectionCheck.seconds)) } catch { return }
            checking = false
        }
        .task(id: started) {
            let origins = APIClient.usesProductionRoutes
                ? ConnectionRegion.allCases.flatMap(\.origins) : [APIClient.development]
            let ready = await ConnectionCheck.confirmedRecovery(origins: origins) {
                if APIClient.usesProductionRoutes { await APIRoutes.production.networkChanged() }
                return await recovered()
            }
            if !Task.isCancelled && !ready { checking = false }
        }
    }

    private func row(_ title: String, count: Int) -> some View {
        HStack(spacing: 12) {
            Group {
                if checking {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
            }.frame(width: 20)
            Text(title).fontWeight(.medium)
            Spacer()
            HStack(spacing: 7) {
                ForEach(0..<count, id: \.self) { _ in
                    Circle().fill(Color.secondary.opacity(checking ? 0.25 : 0.6))
                        .frame(width: 7, height: 7)
                }
            }
        }
        .frame(minHeight: 47)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(checking ? L("Проверка") : L("Нет ответа"))
    }
}
