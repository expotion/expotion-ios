import SwiftUI

enum ConnectionRegion: String, CaseIterable, Sendable {
    case primary, relay, kz, zrh

    var title: String {
        switch self {
        case .primary: "Россия"
        case .relay: "Амстердам"
        case .kz: "Казахстан"
        case .zrh: "Цюрих"
        }
    }

    var origins: [URL] {
        let prefix = "api-\(rawValue)"
        return APIRoutes.productionOrigins.filter {
            $0.host == "\(prefix).expotion.tech" || $0.host == "\(prefix)-cf.expotion.tech"
        }
    }

    static func needsCheck(_ error: Error) -> Bool {
        if case APIError.noReadyRoute = error { return true }
        return APIRoutes.shouldSwitch(after: error)
    }
}

struct ConnectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var results: [URL: Bool] = [:]
    @State private var checking = true
    var probe: APIRoutes.Probe = { await APIRoutes.probeReadiness($0) }
    let retry: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ConnectionArtwork()
                    .frame(width: 117, height: 94)
                    .accessibilityHidden(true)
                Text("Обнаружена проблема\nс подключением")
                    .font(.title2.bold()).padding(.top, 12)
                Text("Причина может быть в вашем VPN или интернете.")
                    .foregroundStyle(.secondary).padding(.top, 9)
                VStack(spacing: 0) {
                    ForEach(ConnectionRegion.allCases, id: \.self) { region in
                        if region != .primary { Divider() }
                        row(region)
                    }
                }
                .padding(.horizontal, 15)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 21))
                .padding(.vertical, 18)
                Text("Попробуйте отключить VPN или сменить сеть с мобильной на Wi-Fi или наоборот.")
                    .fontWeight(.medium)
                Text("Если после повторного подключения проблема остаётся, обратитесь в [службу технической поддержки](https://expotion.tech/app_support).")
                    .font(.subheadline).foregroundStyle(.secondary).tint(.green).padding(.top, 12)
                Button(action: retry) {
                    Text(checking ? "Проверяем подключение…" : "Повторить поиск")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.glassProminent).tint(.green)
                .disabled(checking).padding(.top, 18)
            }
            .font(.callout).multilineTextAlignment(.center)
            .padding(20)
            .overlay(alignment: .topTrailing) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .medium))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel("Закрыть").padding(16)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(646), .large])
        .task { await check() }
    }

    private func row(_ region: ConnectionRegion) -> some View {
        let origins = region.origins
        let up = origins.contains { results[$0] == true }
        let pending = origins.contains { results[$0] == nil }
        return HStack(spacing: 12) {
            Group {
                if up {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else if pending {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
            }.frame(width: 20)
            Text(region.title).fontWeight(.medium)
            Spacer()
            HStack(spacing: 7) {
                ForEach(origins, id: \.self) { url in
                    Circle().fill(results[url] == true ? Color.green : Color.secondary.opacity(results[url] == nil ? 0.25 : 0.6))
                        .frame(width: 7, height: 7)
                }
            }
        }
        .frame(minHeight: 47)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(region.title)
        .accessibilityValue(up ? "Доступно" : pending ? "Проверка" : "Нет ответа")
    }

    private func check() async {
        await withTaskGroup(of: (URL, Bool).self) { group in
            for origin in ConnectionRegion.allCases.flatMap(\.origins) {
                group.addTask { [probe] in (origin, await probe(origin)) }
            }
            for await (url, ready) in group {
                guard !Task.isCancelled else { return }
                results[url] = ready
            }
        }
        checking = false
    }
}
