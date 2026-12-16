import Foundation

nonisolated var appUsesEnglish: Bool {
    Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true
}

/// Russian source strings double as fallbacks. Only developer-defined keys are format strings.
nonisolated func L(_ key: String, _ arguments: CVarArg...) -> String {
    let format = Bundle.main.localizedString(forKey: key, value: key, table: nil)
    guard !arguments.isEmpty else { return format }
    return String(format: format, arguments: arguments)
}
