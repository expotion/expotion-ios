@preconcurrency import AVFoundation
import Observation

@MainActor
protocol CameraAccessProviding {
    var available: Bool { get }
    var authorization: AVAuthorizationStatus { get }
    func requestVideoAccess() async -> Bool
}

private struct SystemCameraAccess: CameraAccessProviding {
    var available: Bool { AVCaptureDevice.default(for: .video) != nil }
    var authorization: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .video) }

    func requestVideoAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }
}

@MainActor
@Observable
final class CameraAccessModel {
    private enum State {
        case checking, ready, unavailable, denied
        case failed(String)
    }

    private let provider: any CameraAccessProviding
    private var state = State.checking

    init(provider: any CameraAccessProviding = SystemCameraAccess()) {
        self.provider = provider
    }

    var message: String? {
        switch state {
        case .unavailable: L("Камера недоступна. Введите код вручную.")
        case .denied: L("Разрешите доступ к камере в настройках или введите код вручную.")
        case .failed(let reason): reason
        case .checking, .ready: nil
        }
    }

    var isReady: Bool { if case .ready = state { true } else { false } }
    var canRetry: Bool { if case .failed = state { true } else { false } }
    var needsSettings: Bool { if case .denied = state { true } else { false } }

    func request() async {
        guard provider.available else {
            state = .unavailable
            return
        }
        switch provider.authorization {
        case .authorized: state = .ready
        case .notDetermined: state = await provider.requestVideoAccess() ? .ready : .denied
        case .denied, .restricted: state = .denied
        @unknown default: state = .unavailable
        }
    }

    func refreshAfterSettings() {
        if needsSettings, provider.authorization == .authorized { state = .ready }
    }

    func reportFailure(_ reason: String) {
        state = .failed(reason)
    }

    func retry() {
        if canRetry { state = .ready }
    }
}
