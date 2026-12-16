import Foundation

enum LegalDocument: String {
    case terms, privacy, consent

    var url: URL {
        URL(string: "https://expotion.tech/" + (appUsesEnglish ? "en/" : "") + rawValue)!
    }
}
