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
    @ObservationIgnored private weak var previousWindow: UIWindow?

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(presentIfNeeded),
            name: UIScene.didActivateNotification, object: nil
        )
    }

    func failed() {
        guard !isOffline else { return }
        isOffline = true
        showAgain()
    }

    func showAgain() {
        guard isOffline, overlay == nil else { return }
        wantsPresentation = true
        presentIfNeeded()
    }

    func restored() {
        guard isOffline else { return }
        isOffline = false
        wantsPresentation = false
        close()
        NotificationCenter.default.post(name: .connectionRestored, object: nil)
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
            recovered: { [weak self] in self?.restored() }
        ))
        host.overrideUserInterfaceStyle = .light
        host.modalPresentationStyle = .pageSheet
        host.view.backgroundColor = .white
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.custom { min($0.maximumDetentValue, 660) }, .large()]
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
    }
}
