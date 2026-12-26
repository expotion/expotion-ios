import UIKit

/// Listen on the editing window so the same tap works in a sheet or its presenting view.
@MainActor
final class KeyboardDismissal: NSObject, UIGestureRecognizerDelegate {
    private weak var scene: UIScene?
    private weak var editor: UIView?
    private let tap = UITapGestureRecognizer()

    init(scene: UIScene) {
        self.scene = scene
        super.init()
        tap.addTarget(self, action: #selector(dismiss))
        tap.delegate = self
        tap.cancelsTouchesInView = false
        tap.delaysTouchesEnded = false
        for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(begin), name: name, object: nil)
        }
        for name in [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(end), name: name, object: nil)
        }
    }

    @objc private func begin(_ notification: Notification) {
        guard let field = notification.object as? UIView, let window = field.window,
              window.windowScene === scene else { return }
        editor = field
        if tap.view !== window { window.addGestureRecognizer(tap) }
    }

    @objc private func end(_ notification: Notification) {
        guard let field = notification.object as? UIView, field === editor else { return }
        editor = nil
        tap.view?.removeGestureRecognizer(tap)
    }

    @objc private func dismiss() {
        editor?.resignFirstResponder()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard editor?.isFirstResponder == true else { return false }
        var view = touch.view
        while let current = view {
            if current is UIControl || current is UITextInput || current is UISearchBar { return false }
            view = current.superview
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }
}
