import Foundation
import Observation
import AppMetricaCore
@preconcurrency import Varioqub

struct RemoteFeatureValues: Equatable {
    let voiceEnabled: Bool
    let voiceDailyLimit: Int
    let telegramBannerEnabled: Bool

    init(read: (String) -> String? = { _ in nil }) {
        func flag(_ name: String) -> Bool {
            switch read(name)?.lowercased() {
            case "false", "0": false
            default: true
            }
        }
        voiceEnabled = flag("voice_enabled")
        voiceDailyLimit = max(0, Int(read("voice_daily_limit") ?? "") ?? 0)
        telegramBannerEnabled = flag("telegram_banner_enabled")
    }
}

@MainActor @Observable
final class RemoteFeatures {
    static let shared = RemoteFeatures()
    private var values = RemoteFeatureValues()
    private var initialized = false
    private var fetching = false
    private var analyticsStarted = false
    private var analyticsEnabled = false

    func reportFoodInput(_ method: FoodInputMethod) {
        guard analyticsStarted, analyticsEnabled else { return }
        AppMetrica.reportEvent(name: "food_input", parameters: ["method": method.rawValue], onFailure: nil)
    }

    var voiceEnabled: Bool { values.voiceEnabled }
    var voiceDailyLimit: Int { values.voiceDailyLimit }
    var telegramBannerEnabled: Bool { values.telegramBannerEnabled }

    // Functional configuration only. No account IDs, client features or experiment reporter.
    func refresh() {
        guard APIClient.usesProductionRoutes, !fetching else { return }
        let sdk = VarioqubFacade.shared
        if !initialized {
            initialized = true
            var config = VarioqubConfig.default
            config.fetchThrottle = 900
            sdk.initialize(clientId: "appmetrica.6406714", config: config, idProvider: nil, reporter: nil)
            readActiveValues()
        }
        fetching = true
        sdk.fetchAndActivateConfig { [weak self] _ in
            Task { @MainActor in
                self?.fetching = false
                self?.readActiveValues()
            }
        }
    }

    private func readActiveValues() {
        let active = RemoteFeatureValues { key in
            VarioqubFacade.shared.getValue(for: VarioqubFlag(rawValue: key)).value?.rawValue
        }
        if active != values { values = active }
    }

    func setAnalytics(_ enabled: Bool) {
        guard APIClient.usesProductionRoutes else { return }
        guard enabled != analyticsEnabled else { return }
        if analyticsStarted {
            analyticsEnabled = enabled
            AppMetrica.setDataSendingEnabled(enabled)
            return
        }
        guard enabled, let config = AppMetricaConfiguration(apiKey: "5fe408a2-e3e4-4ff0-9b90-4a4b12f6555b") else { return }
        config.appOpenTrackingEnabled = false
        config.locationTracking = false
        config.accurateLocationTracking = false
        config.advertisingIdentifierTrackingEnabled = false
        config.revenueAutoTrackingEnabled = false
        config.dataSendingEnabled = true
        AppMetrica.activate(with: config)
        analyticsStarted = true
        analyticsEnabled = true
    }
}
