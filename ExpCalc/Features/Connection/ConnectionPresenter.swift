import SwiftUI
import UIKit

extension Notification.Name {
    static let connectionRestored = Notification.Name("expotion.connectionRestored")
}

/// One presentation per outage. Dismissing it leaves the current editor intact.
@MainActor @Observable
final class ConnectionPresenter: NSObject, UISheetPresentationControllerDelegate {
    static let shared = ConnectionPresenter()

    private(set) var isOffline = false
    @ObservationIgnored private var wantsPresentation = false
    @ObservationIgnored private var overlay: UIWindow?
    @ObservationIgnored private var confirmation: UIWindow?
    @ObservationIgnored private var autoClose: Task<Void, Never>?
    @ObservationIgnored private weak var previousWindow: UIWindow?

    @ObservationIgnored var verifyRecovery: @MainActor ([String: OwnedRead]) async -> Bool = { _ in false }
    @ObservationIgnored private var failedReads: [String: OwnedRead] = [:]

    struct OwnedRead: Sendable {
        let request: APIRequest
        let owner: String?
    }
    @ObservationIgnored private var failureRevision = UUID()
    @ObservationIgnored private var verifying = false
    var isPresenting: Bool { overlay != nil }

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(presentIfNeeded),
            name: UIScene.didActivateNotification, object: nil
        )
    }

    func failed(_ request: APIRequest, owner: String?) {
        failureRevision = UUID()
        if request.isRead && !request.isAuthentication && request.body == nil {
            failedReads[request.path] = OwnedRead(request: request, owner: owner)
        }
        guard !isOffline else { return }
        autoClose?.cancel()
        confirmation = nil
        isOffline = true
        showAgain()
    }

    func showAgain() {
        guard isOffline else { return }
        if let overlay {
            wantsPresentation = overlay.rootViewController?.presentedViewController?.isBeingDismissed == true
            return
        }
        wantsPresentation = true
        presentIfNeeded()
    }

    func confirmRecovery() async -> Bool {
        guard isOffline, !verifying, !Task.isCancelled else { return !isOffline }
        verifying = true
        defer { verifying = false }
        let revision = failureRevision
        guard await verifyRecovery(failedReads), !Task.isCancelled,
              failureRevision == revision else { return false }
        failedReads.removeAll()
        isOffline = false
        wantsPresentation = false
        if overlay == nil { showConfirmation() }
        autoClose = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard let self, !self.isOffline else { return }
            self.confirmation = nil
            self.close()
        }
        NotificationCenter.default.post(name: .connectionRestored, object: nil)
        return true
    }

    // After an explicit offline choice, keep the current editor and keyboard usable.
    private func showConfirmation() {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return }
        let window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: ConnectionSuccess()
            .padding(22).frame(maxWidth: 310).fixedSize(horizontal: false, vertical: true)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28))
            .frame(maxWidth: .infinity, maxHeight: .infinity))
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.windowLevel = .normal + 1
        window.isUserInteractionEnabled = false
        confirmation = window
        window.isHidden = false
    }

    @objc private func presentIfNeeded() {
        guard wantsPresentation, overlay == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) else { return }
        wantsPresentation = false

        // A separate window avoids presenting on a search/login sheet that may itself be dismissing.
        let window = UIWindow(windowScene: scene)
        let root = UIViewController()
        root.view.backgroundColor = .clear
        window.rootViewController = root
        window.windowLevel = .normal + 1
        previousWindow = scene.keyWindow
        previousWindow?.endEditing(true)
        overlay = window
        window.makeKeyAndVisible()

        let host = UIHostingController(rootView: ConnectionSheet(
            close: { [weak self] in self?.close() },
            recovered: { [weak self] in await self?.confirmRecovery() ?? false }
        ))
        host.overrideUserInterfaceStyle = .light
        host.modalPresentationStyle = .pageSheet
        host.view.backgroundColor = .white
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.custom { min($0.maximumDetentValue, 710) }, .large()]
            sheet.prefersGrabberVisible = true
            sheet.delegate = self
        }
        root.present(host, animated: true)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        removeOverlay()
    }

    private func close() {
        guard let root = overlay?.rootViewController else { return }
        guard let sheet = root.presentedViewController else {
            removeOverlay()
            return
        }
        sheet.dismiss(animated: true) { [weak self] in self?.removeOverlay() }
    }

    private func removeOverlay() {
        overlay?.isHidden = true
        overlay = nil
        previousWindow?.makeKey()
        previousWindow = nil
        if wantsPresentation { presentIfNeeded() }
    }
}
