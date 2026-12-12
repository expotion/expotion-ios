import Foundation

enum AppEnvironment {
    static let isProduction = Bundle.main.object(forInfoDictionaryKey: "ExpotionAPIEnvironment") as? String == "production"

    // Preserve existing keys in both shipping app and standard dev builds.
    static func key(_ name: String, production: Bool = isProduction,
                    bundleID: String? = Bundle.main.bundleIdentifier) -> String {
        guard production, bundleID == "ru.expcalc.app.dev" || bundleID == "ru.expcalc.app.dev.widgets"
        else { return name }
        return "production." + name
    }
}
