import SwiftUI

@main
struct ExpotionWatchApp: App {
    @State private var model: WatchVoiceModel
    @Environment(\.scenePhase) private var phase

    init() {
        let link = WatchPhoneLink()
        let model = WatchVoiceModel(phone: link, mic: WatchMicrophone())
        link.onReachable = { [weak model] in model?.phoneReached() }
        _model = State(initialValue: model)
    }

    var body: some Scene {
        WindowGroup {
            WatchVoiceView(model: model)
                .onChange(of: phase, initial: true) { _, value in
                    if value == .active { model.activate() }
                    if value == .background { model.background() }
                }
        }
    }
}
