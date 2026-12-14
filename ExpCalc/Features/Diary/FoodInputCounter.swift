import Foundation

enum FoodInputMethod: String {
    case manual, voice
}

/// One counter lives with each draft, including partial saves and retries.
/// The random dictation key never leaves the draft or enters the SDK.
@MainActor
final class FoodInputCounter {
    private var counted = Set<UUID>()
    private let send: (FoodInputMethod) -> Void

    init(send: @escaping (FoodInputMethod) -> Void = { RemoteFeatures.shared.reportFoodInput($0) }) {
        self.send = send
    }

    func record(voiceInputID: UUID?) {
        guard let voiceInputID else {
            send(.manual)
            return
        }
        if counted.insert(voiceInputID).inserted { send(.voice) }
    }
}
