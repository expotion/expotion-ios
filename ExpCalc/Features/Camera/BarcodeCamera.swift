@preconcurrency import AVFoundation

final class BarcodeCamera: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let labels = LabelReader()

    func setPreview(angle: CGFloat, size: CGSize) {
        labels.setPreview(angle: angle, size: size)
    }

    private let queue = DispatchQueue(label: "ru.exp-calc.barcode")
    private let ignoredCode: String?
    private let onRead: @MainActor (String) -> Void
    private let onLines: @MainActor (BarcodeCamera, [String]) -> Void
    private let onError: @MainActor (String) -> Void
    private let onStatus: @MainActor (BarcodeCamera, ScannerCameraStatus) -> Void
    // Camera device changes, session lifecycle, and code delivery are serialized here.
    private var device: AVCaptureDevice?
    private var deliveredCode = false
    private var shouldRun = false
    private var attemptedRecovery = false

    init(
        ignoredCode: String?,
        onRead: @escaping @MainActor (String) -> Void,
        onLines: @escaping @MainActor (BarcodeCamera, [String]) -> Void,
        onError: @escaping @MainActor (String) -> Void,
        onStatus: @escaping @MainActor (BarcodeCamera, ScannerCameraStatus) -> Void
    ) {
        self.ignoredCode = ignoredCode
        self.onRead = onRead
        self.onLines = onLines
        self.onError = onError
        self.onStatus = onStatus
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(runtimeError(_:)),
            name: AVCaptureSession.runtimeErrorNotification, object: session
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(interruptionEnded(_:)),
            name: AVCaptureSession.interruptionEndedNotification, object: session
        )
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    func start(onReady: @escaping @MainActor @Sendable () -> Void) {
        queue.async { [self] in
            shouldRun = true
            if configure() {
                configureFocusAndZoom()
                session.startRunning()
            }
            guard session.isRunning else {
                reportFailure()
                return
            }
            publishStatus()
            Task { @MainActor in onReady() }
        }
    }

    func stop() {
        queue.async { [self] in
            shouldRun = false
            labels.setPaused(true)
            if let device, device.torchMode == .on, (try? device.lockForConfiguration()) != nil {
                device.torchMode = .off
                device.unlockForConfiguration()
            }
            if session.isRunning { session.stopRunning() }
        }
    }

    func focus(at point: CGPoint) {
        queue.async { [self] in
            withDevice { device in
                if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusPointOfInterest = point
                    device.focusMode = .continuousAutoFocus
                }
                if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposurePointOfInterest = point
                    device.exposureMode = .continuousAutoExposure
                }
            }
        }
    }

    func zoom(by scale: CGFloat) {
        guard scale.isFinite, scale > 0 else { return }
        queue.async { [self] in
            withDevice { device in
                let bounds = zoomBounds(for: device)
                device.videoZoomFactor = min(bounds.upperBound, max(bounds.lowerBound, device.videoZoomFactor * scale))
            }
            publishStatus()
        }
    }

    func zoom(to displayFactor: CGFloat) {
        guard displayFactor.isFinite, displayFactor > 0 else { return }
        queue.async { [self] in
            withDevice { device in
                let bounds = zoomBounds(for: device)
                let factor = displayFactor / device.displayVideoZoomFactorMultiplier
                device.videoZoomFactor = min(bounds.upperBound, max(bounds.lowerBound, factor))
            }
            publishStatus()
        }
    }

    func resetCodeDelivery() {
        queue.async { [self] in
            deliveredCode = false
            labels.setPaused(false)
        }
    }

    func toggleTorch() {
        queue.async { [self] in
            withDevice { device in
                if device.torchMode == .on {
                    device.torchMode = .off
                } else if device.isTorchAvailable, device.isTorchModeSupported(.on) {
                    try? device.setTorchModeOn(level: CameraPolicy.torchLevel)
                }
            }
            publishStatus()
        }
    }

    private func configure() -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
        guard let device = preferredDevice(),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return false }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)
        let groceryTypes: [AVMetadataObject.ObjectType] = [.ean8, .ean13, .upce, .itf14, .code128]
        let supportedTypes = groceryTypes.filter { output.availableMetadataObjectTypes.contains($0) }
        guard !supportedTypes.isEmpty else { return false }
        output.metadataObjectTypes = supportedTypes
        output.setMetadataObjectsDelegate(self, queue: queue)
        labels.attach(to: session) { [weak self] lines in
            guard let self else { return }
            queue.async { [self] in
                guard shouldRun, !deliveredCode else { return }
                Task { @MainActor in self.onLines(self, lines) }
            }
        }
        self.device = device
        return true
    }

    private func preferredDevice() -> AVCaptureDevice? {
        // Virtual wide + ultrawide cameras can switch optics during close focusing.
        let backTypes: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera
        ]
        return backTypes.lazy.compactMap { AVCaptureDevice.default($0, for: .video, position: .back) }.first
            ?? AVCaptureDevice.default(for: .video)
    }

    private func configureFocusAndZoom() {
        withDevice { device in
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isAutoFocusRangeRestrictionSupported { device.autoFocusRangeRestriction = .near }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { device.whiteBalanceMode = .continuousAutoWhiteBalance }
            let bounds = zoomBounds(for: device)
            let oneX = 1 / device.displayVideoZoomFactorMultiplier
            device.videoZoomFactor = min(bounds.upperBound, max(bounds.lowerBound, oneX))
        }
    }

    private func withDevice(_ operation: (AVCaptureDevice) -> Void) {
        guard shouldRun, let device, (try? device.lockForConfiguration()) != nil else { return }
        defer { device.unlockForConfiguration() }
        operation(device)
    }

    private func zoomBounds(for device: AVCaptureDevice) -> ClosedRange<CGFloat> {
        CameraPolicy.zoomBounds(
            deviceRange: device.minAvailableVideoZoomFactor...device.maxAvailableVideoZoomFactor,
            multiplier: device.displayVideoZoomFactorMultiplier
        )
    }

    private func publishStatus() {
        guard let device else { return }
        let bounds = zoomBounds(for: device)
        let multiplier = device.displayVideoZoomFactorMultiplier
        let status = ScannerCameraStatus(
            zoom: device.videoZoomFactor * multiplier,
            zoomOptions: CameraPolicy.zoomOptions(in: bounds, multiplier: multiplier),
            hasTorch: device.hasTorch && device.isTorchAvailable,
            torchOn: device.torchMode == .on
        )
        Task { @MainActor in self.onStatus(self, status) }
    }

    @objc private func runtimeError(_ notification: Notification) {
        let reset = (notification.userInfo?[AVCaptureSessionErrorKey] as? AVError)?.code == .mediaServicesWereReset
        queue.async { [self] in
            guard shouldRun else { return }
            if reset, !session.isRunning, !attemptedRecovery {
                attemptedRecovery = true
                session.startRunning()
            }
            if session.isRunning { publishStatus() }
            else { reportFailure() }
        }
    }

    @objc private func interruptionEnded(_ notification: Notification) {
        queue.async { [self] in
            guard shouldRun else { return }
            if !session.isRunning { session.startRunning() }
            publishStatus()
        }
    }

    private func reportFailure() {
        Task { @MainActor in
            self.onError(L("Не удалось запустить камеру. Введите код вручную."))
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard shouldRun, !deliveredCode else { return }
        let code = metadataObjects.lazy
            .compactMap { ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }
            .compactMap(BarcodeQuery.exactCode)
            .first { $0 != self.ignoredCode }
        guard let code else { return }
        deliveredCode = true
        labels.setPaused(true)
        Task { @MainActor in self.onRead(code) }
    }
}
