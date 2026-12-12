@preconcurrency import AVFoundation
import SwiftUI
import UIKit

struct ScannerCameraStatus: Sendable {
    var zoom: CGFloat = 1
    var zoomOptions: [CGFloat] = []
    var hasTorch = false
    var torchOn = false
}

@MainActor
@Observable
final class ScannerControls {
    var status = ScannerCameraStatus()
    weak var worker: BarcodeCamera?
}

struct CameraPreview: UIViewRepresentable {
    let controls: ScannerControls
    let ignoredCode: String?
    let onRead: @MainActor (String) -> Void
    let onLines: @MainActor ([String]) -> Void
    let onError: @MainActor (String) -> Void

    func makeCoordinator() -> BarcodeCamera {
        BarcodeCamera(ignoredCode: ignoredCode, onRead: onRead, onLines: { [weak controls] worker, lines in
            guard controls?.worker === worker else { return }
            onLines(lines)
        }, onError: onError, onStatus: { [weak controls] worker, status in
            guard controls?.worker === worker else { return }
            controls?.status = status
        })
    }

    func makeUIView(context: Context) -> CameraSurface {
        let view = CameraSurface()
        let worker = context.coordinator
        view.worker = worker
        controls.worker = worker
        view.preview.session = worker.session
        view.preview.videoGravity = .resizeAspectFill
        context.coordinator.start { [weak view] in
            view?.setNeedsLayout()
        }
        return view
    }

    func updateUIView(_ uiView: CameraSurface, context: Context) {}

    static func dismantleUIView(_ uiView: CameraSurface, coordinator: BarcodeCamera) {
        coordinator.stop()
        uiView.preview.session = nil
    }
}

final class CameraSurface: UIView {
    weak var worker: BarcodeCamera?
    private let focusIndicator = UIView()
    private var hideIndicator: Task<Void, Never>?
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        let tap = UITapGestureRecognizer(target: self, action: #selector(focusTap(_:)))
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(zoomPinch(_:)))
        tap.require(toFail: pinch)
        addGestureRecognizer(tap)
        addGestureRecognizer(pinch)
        focusIndicator.layer.borderColor = UIColor.systemYellow.cgColor
        focusIndicator.layer.borderWidth = 2
        focusIndicator.layer.cornerRadius = 8
        focusIndicator.bounds = CGRect(x: 0, y: 0, width: 52, height: 52)
        focusIndicator.isUserInteractionEnabled = false
        focusIndicator.isHidden = true
        addSubview(focusIndicator)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let connection = preview.connection else { return }
        let angle: CGFloat = switch window?.windowScene?.effectiveGeometry.interfaceOrientation {
        case .landscapeLeft: 0
        case .landscapeRight: 180
        case .portraitUpsideDown: 270
        default: 90
        }
        if connection.isVideoRotationAngleSupported(angle), connection.videoRotationAngle != angle {
            connection.videoRotationAngle = angle
        }
        worker?.setPreview(angle: connection.videoRotationAngle, size: bounds.size)
    }

    @objc private func focusTap(_ recognizer: UITapGestureRecognizer) {
        guard preview.connection != nil else { return }
        let point = recognizer.location(in: self)
        worker?.focus(at: preview.captureDevicePointConverted(fromLayerPoint: point))
        hideIndicator?.cancel()
        focusIndicator.center = point
        focusIndicator.isHidden = false
        hideIndicator = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            self?.focusIndicator.isHidden = true
        }
    }

    @objc private func zoomPinch(_ recognizer: UIPinchGestureRecognizer) {
        guard recognizer.state == .changed else { return }
        worker?.zoom(by: recognizer.scale)
        recognizer.scale = 1
    }
}
