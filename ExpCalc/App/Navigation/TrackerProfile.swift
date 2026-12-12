import ExpotionDesign
import SwiftUI
import UIKit

struct TrackerProfile<Header: View>: View {
    let api: APIClient
    let email: String
    @Binding var profilePath: [ProfileRoute]
    @Binding var isProMode: Bool
    @Binding var showsNutritionActivity: Bool
    let nutritionSurfaces: NutritionSurfaces
    let contentInset: CGFloat
    let canEditGoals: Bool
    let goalsError: String?
    let editGoals: () -> Void
    let retryGoals: () -> Void
    let signOut: () -> Void
    let onLogin: (() -> Void)?
    @ViewBuilder let header: () -> Header
    @Environment(RecordDeletionUndo.self) private var deletionUndo

    var body: some View {
        NavigationStack(path: $profilePath) {
            profile
                .navigationTitle("Профиль")
                .toolbar(isProMode ? .hidden : .visible, for: .navigationBar)
                .navigationDestination(for: ProfileRoute.self) { route in
                    switch route {
                    case .account:
                        ProfileAccountView(icon: TrackerProfileAssets.appIcon, email: email, onLogout: signOut)
                    case .proSettings:
                        TrackerProSettings(isEnabled: $isProMode)
                    case .cache:
                        CacheSettings(api: api)
                    case .activitySettings:
                        TrackerActivitySettings(
                            isEnabled: Binding(
                                get: { showsNutritionActivity },
                                set: { enabled in
                                    nutritionSurfaces.resetActivityPreference()
                                    showsNutritionActivity = enabled
                                }
                            ),
                            isProMode: isProMode,
                            error: nutritionSurfaces.error
                        )
                    }
                }
        }
    }

    private var profile: some View {
        List {
            if isProMode {
                header()
                    .listRowInsets(.init())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Section {
                if let onLogin {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Войдите, чтобы сохранить данные").expFont(.headline)
                        ExpPrimaryButton(title: "Войти") {
                            Task {
                                await deletionUndo.finishBeforeLogin()
                                onLogin()
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("profile.login")
                    }
                    .padding(.vertical, 6)
                } else {
                    NavigationLink(value: ProfileRoute.account) {
                        ProfileIdentityRow(icon: TrackerProfileAssets.appIcon, email: email)
                    }
                    .accessibilityIdentifier("profile.account")
                }
            }

            Section {
                NavigationLink(value: ProfileRoute.proSettings) {
                    ProfileSettingRow(title: "Режим эксперта", icon: "slider.horizontal.3", color: .blue)
                }
                .accessibilityIdentifier("profile.proSettings")
                NavigationLink(value: ProfileRoute.activitySettings) {
                    ProfileSettingRow(title: "Эфир активности", icon: "waveform.path", color: ExpCalcStyle.green)
                }
                .accessibilityIdentifier("profile.activitySettings")
                NavigationLink(value: ProfileRoute.cache) {
                    ProfileSettingRow(title: "Использование памяти", icon: "internaldrive.fill", color: .indigo)
                }
                .accessibilityIdentifier("profile.cache")
                Button(action: editGoals) {
                    ProfileSettingRow(title: "Цели", icon: "target", color: ExpCalcStyle.green, showsChevron: true)
                }
                .buttonStyle(.plain)
                .disabled(!canEditGoals)
                if let goalsError {
                    Button(action: retryGoals) {
                        ProfileSettingRow(title: "Повторить загрузку целей", icon: "arrow.clockwise", color: .blue)
                    }
                    .buttonStyle(.plain)
                    Text(goalsError).expFont(.footnote).foregroundStyle(.secondary)
                }
                if onLogin == nil {
                    Button(role: .destructive, action: signOut) {
                        ProfileSettingRow(title: "Выйти", icon: "rectangle.portrait.and.arrow.right", color: .red)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("profile.logout")
                }
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.bottom, contentInset, for: .scrollContent)
        .contentMargins(.top, 0, for: .scrollContent)
    }

}

private struct ProfileIdentityRow: View {
    let icon: Image
    let email: String

    var body: some View {
        HStack(spacing: 12) {
            icon.resizable().scaledToFit().frame(width: 48, height: 48)
                .clipShape(.rect(cornerRadius: 12)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("ExpCalc").expFont(.headline)
                if !email.isEmpty {
                    Text(email).expFont(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 7)
    }
}

private struct ProfileAccountView: View {
    let icon: Image
    let email: String
    let onLogout: () -> Void
    @State private var confirmingDeletion = false
    @State private var showingDeletionAvailability = false

    var body: some View {
        List {
            Section {
                ProfileIdentityRow(icon: icon, email: email)
            }
            Section {
                Button(role: .destructive, action: onLogout) {
                    ProfileSettingRow(title: "Выйти из аккаунта", icon: "rectangle.portrait.and.arrow.right", color: .red)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("account.logout")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Аккаунт")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom) {
            Button(role: .destructive) {
                confirmingDeletion = true
            } label: {
                ProfileSettingRow(title: "Удалить аккаунт", icon: "trash", color: .red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .accessibilityIdentifier("profile.deleteAccount")
        }
        .alert("Удалить аккаунт ExpCalc?", isPresented: $confirmingDeletion) {
            Button("Удалить аккаунт", role: .destructive) {
                showingDeletionAvailability = true
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Данные твоего аккаунта, включая записи дневника, историю веса и воды, будут удалены без возможности восстановления.")
        }
        .alert("Удаление аккаунта пока недоступно", isPresented: $showingDeletionAvailability) {
            Button("ОК", role: .cancel) {}
        }
    }
}

private struct ProfileSettingRow: View {
    let title: String
    let icon: String
    let color: Color
    var showsChevron = false

    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color, in: .rect(cornerRadius: 7))
                .accessibilityHidden(true)
            Text(title)
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            if showsChevron {
                ExpSymbol("chevron.right", size: 13, weight: .semibold)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 33)
        .contentShape(Rectangle())
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 43 }
    }
}

@MainActor
private enum TrackerProfileAssets {
    static let appIcon: Image = {
        let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
        let primaryIcon = icons?["CFBundlePrimaryIcon"] as? [String: Any]
        let iconFiles = primaryIcon?["CFBundleIconFiles"] as? [String]
        if let iconName = iconFiles?.last, let icon = UIImage(named: iconName) {
            return Image(uiImage: icon)
        }
        return Image("ExpCalcMark")
    }()
}
