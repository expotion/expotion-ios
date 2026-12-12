@preconcurrency import AVFoundation
import SwiftUI
import UIKit

struct BarcodeCaptureView: View {
    let onCode: (String) -> Void
    let onBack: () -> Void
    let onManual: () -> Void
    var resolving = false
    let onLines: ([String]) -> Void
    let ignoredCode: String?

    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var cameraAllowed = false
    @State private var cameraProblem: String?
    @State private var needsSettings = false
    @State private var scannedCode: String?
    @State private var camera = ScannerControls()

    var body: some View {
        ZStack {
            Color.black
            if cameraAllowed, cameraProblem == nil, scenePhase != .background {
                CameraPreview(
                    controls: camera, ignoredCode: ignoredCode,
                    onRead: receiveCode,
                    onLines: { lines in onLines(lines) },
                    onError: { cameraProblem = $0 }
                )
                .accessibilityHidden(true)
            }
            cameraMessage
        }
        .overlay(alignment: .top) {
            HStack(spacing: 12) {
                ExpIconButton(title: "Назад", icon: "chevron.left", action: onBack)
                    .accessibilityIdentifier("barcode.camera.back")
                Spacer(minLength: 0)
                Button(action: onManual) {
                    Label("Ручной ввод", fixedSymbol: "pencil", size: 16)
                        .expFont(.subheadline, weight: .semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityIdentifier("barcode.camera.manual")
            }
            .padding(12)
        }
        .overlay(alignment: .bottom) {
            if cameraAllowed, cameraProblem == nil {
                HStack {
                    zoomMenu
                    Spacer()
                    ExpIconButton(
                        title: camera.status.torchOn ? "Выключить фонарик" : "Включить фонарик",
                        icon: camera.status.torchOn ? "bolt.fill" : "bolt.slash"
                    ) {
                        camera.worker?.toggleTorch()
                    }
                    .disabled(!camera.status.hasTorch)
                    .opacity(camera.status.hasTorch ? 1 : 0.4)
                    .accessibilityIdentifier("barcode.camera.torch")
                }
                .padding(12)
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .clipShape(.rect(cornerRadius: 28))
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, needsSettings, AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
                needsSettings = false
                cameraProblem = nil
                cameraAllowed = true
            }
        }
        .task {
            guard AVCaptureDevice.default(for: .video) != nil else {
                cameraProblem = "Камера недоступна. Введите код вручную."
                return
            }
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                cameraAllowed = true
            case .notDetermined:
                cameraAllowed = await AVCaptureDevice.requestAccess(for: .video)
                if !cameraAllowed { showPermissionMessage() }
            case .denied, .restricted:
                showPermissionMessage()
            @unknown default:
                cameraProblem = "Камера недоступна. Введите код вручную."
            }
        }
    }

    @ViewBuilder private var cameraMessage: some View {
        if let cameraProblem {
            VStack(spacing: 10) {
                Label(cameraProblem, fixedSymbol: "camera")
                    .multilineTextAlignment(.center)
                if needsSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                    Button("Открыть настройки") { openURL(url) }
                        .buttonStyle(.glass)
                } else if cameraAllowed {
                    Button("Подключить камеру снова") { self.cameraProblem = nil }
                        .buttonStyle(.glass)
                }
            }
            .expFont(.subheadline)
            .padding(.horizontal, 18)
            .padding(.vertical, 60)
        } else if resolving {
            BarcodeLoadingIndicator()
        } else if scannedCode != nil {
            Button {
                scannedCode = nil
                camera.worker?.resetCodeDelivery()
            } label: {
                Label("Сканировать ещё раз", fixedSymbol: "barcode.viewfinder")
            }
            .buttonStyle(.glass)
            .accessibilityIdentifier("barcode.camera.retry")
        } else if !cameraAllowed {
            ProgressView("Подключаем камеру")
        }
    }

    private var zoomMenu: some View {
        Menu {
            ForEach(camera.status.zoomOptions, id: \.self) { level in
                Button {
                    camera.worker?.zoom(to: level)
                } label: {
                    if abs(level - camera.status.zoom) < 0.06 {
                        Label(zoomLabel(level), fixedSymbol: "checkmark", size: 12)
                    } else {
                        Text(zoomLabel(level))
                    }
                }
            }
        } label: {
            Text(zoomLabel(camera.status.zoom))
                .expFont(.subheadline, weight: .semibold)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .disabled(camera.status.zoomOptions.count < 2)
        .accessibilityLabel("Масштаб")
        .accessibilityValue(zoomLabel(camera.status.zoom))
        .accessibilityIdentifier("barcode.camera.zoom")
    }

    private func zoomLabel(_ zoom: CGFloat) -> String {
        Double(zoom).formatted(.number.precision(.fractionLength(0...1))) + "×"
    }

    private func showPermissionMessage() {
        cameraProblem = "Разрешите доступ к камере в настройках или введите код вручную."
        needsSettings = true
    }

    private func receiveCode(_ code: String) {
        guard scannedCode == nil, !resolving else { return }
        scannedCode = code
        onCode(code)
    }

    nonisolated static func normalize(_ raw: String) -> String? {
        let code = raw.filter { !$0.isWhitespace }
        guard (8...14).contains(code.utf8.count),
              code.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return code
    }
}

private struct ScannerCameraStatus: Sendable {
    var zoom: CGFloat = 1
    var zoomOptions: [CGFloat] = []
    var hasTorch = false
    var torchOn = false
}

@MainActor
@Observable
private final class ScannerControls {
    var status = ScannerCameraStatus()
    weak var worker: BarcodeCamera?
}

private struct CameraPreview: UIViewRepresentable {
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

private final class CameraSurface: UIView {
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
        worker?.labels.setPreview(angle: connection.videoRotationAngle, size: bounds.size)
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

private final class BarcodeCamera: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    let labels = LabelReader()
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
                    try? device.setTorchModeOn(level: 0.5)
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
        let low = device.minAvailableVideoZoomFactor
        let high = min(device.maxAvailableVideoZoomFactor, 4 / device.displayVideoZoomFactorMultiplier)
        return low...max(low, high)
    }

    private func publishStatus() {
        guard let device else { return }
        let bounds = zoomBounds(for: device)
        let multiplier = device.displayVideoZoomFactorMultiplier
        let minimum = bounds.lowerBound * multiplier
        let maximum = bounds.upperBound * multiplier
        let options: [CGFloat] = [0.5, 1, 2, 3, 4]
        let status = ScannerCameraStatus(
            zoom: device.videoZoomFactor * multiplier,
            zoomOptions: options.filter { $0 >= minimum - 0.02 && $0 <= maximum + 0.02 },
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
            self.onError("Не удалось запустить камеру. Введите код вручную.")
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
            .compactMap(BarcodeCaptureView.normalize)
            .first { $0 != self.ignoredCode }
        guard let code else { return }
        deliveredCode = true
        labels.setPaused(true)
        Task { @MainActor in self.onRead(code) }
    }
}

struct VoiceCaptureView: View {
    let onRecording: (Data, String) async throws -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var recorder: AVAudioRecorder?
    @State private var startedAt: Date?
    @State private var pendingAudio: Data?
    @State private var samples: [CGFloat] = []
    @State private var recordedDuration: TimeInterval = 0
    @State private var player: AVAudioPlayer?
    @State private var playback: Task<Void, Never>?
    @State private var upload: Task<Void, Never>?
    @State private var isRequestingPermission = false
    @State private var isVisible = false
    @State private var errorMessage: String?
    @State private var needsSettings = false

    var body: some View {
        VStack(spacing: 12) {
            if let errorMessage {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(errorMessage, fixedSymbol: "exclamationmark.circle")
                            .expFont(.subheadline)
                            .foregroundStyle(.red)
                        if needsSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                            Button("Открыть настройки") { openURL(url) }.buttonStyle(.glass).tint(.primary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .defaultScrollAnchor(.bottom)
            } else {
                Spacer(minLength: 0)
            }
            recorderBar
        }
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .onAppear { isVisible = true }
        .onDisappear {
            isVisible = false
            stopRecording()
            stopPlayback()
            upload?.cancel()
            upload = nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { stopPlayback() }
            if phase == .background, recorder != nil {
                stopRecording()
                errorMessage = "Запись прервана. Начните её заново."
            }
        }
        .task(id: startedAt) {
            guard let startedAt else { return }
            while !Task.isCancelled, let recorder {
                recorder.updateMeters()
                let decibels = CGFloat(recorder.averagePower(forChannel: 0))
                samples.append(max(0.07, min(1, (decibels + 54) / 54)))
                if Date().timeIntervalSince(startedAt) >= 119 {
                    finishRecording()
                    return
                }
                do { try await Task.sleep(for: .milliseconds(90)) }
                catch { return }
            }
        }
    }

    private var recorderBar: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if upload != nil {
                    capsule {
                        ProgressView("Распознаём запись…")
                            .frame(maxWidth: .infinity)
                    }
                } else if let startedAt {
                    roundButton("Удалить запись", icon: "trash", action: discardRecording)
                    capsule {
                        TimelineView(.periodic(from: startedAt, by: 1)) { context in
                            HStack(spacing: 7) {
                                Circle().fill(.red).frame(width: 7, height: 7)
                                duration(context.date.timeIntervalSince(startedAt))
                                VoiceWaveform(levels: Array(samples.suffix(28)), tint: ExpCalcStyle.green)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("Идёт запись")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    roundButton("Остановить запись", icon: "stop.fill", tint: .red, action: finishRecording)
                } else if pendingAudio != nil {
                    roundButton("Удалить запись", icon: "trash", action: discardRecording)
                    capsule {
                        Button(action: togglePlayback) {
                            HStack(spacing: 8) {
                                Image(systemName: playback == nil ? "play.fill" : "pause.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.primary)
                                VoiceWaveform(levels: previewSamples, tint: ExpCalcStyle.green)
                                duration(recordedDuration)
                            }
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(playback == nil ? "Прослушать запись" : "Приостановить воспроизведение")
                        .accessibilityValue(Duration.seconds(Int(recordedDuration)).formatted(.time(pattern: .minuteSecond)))
                    }
                    roundButton("Распознать запись", icon: "arrow.up", action: sendRecording)
                } else {
                    capsule {
                        Button(action: requestRecording) {
                            Text(isRequestingPermission ? "Подключаем микрофон…" : "Назови продукты и количество")
                                .expFont(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isRequestingPermission)
                    }
                    roundButton("Начать запись", icon: "mic.fill", action: requestRecording)
                        .disabled(isRequestingPermission)
                }
            }
        }
    }

    private var previewSamples: [CGFloat] {
        guard samples.count > 28 else { return samples }
        return (0..<28).map { index in
            let lower = index * samples.count / 28
            let upper = (index + 1) * samples.count / 28
            return samples[lower..<upper].max() ?? 0
        }
    }

    private func duration(_ seconds: TimeInterval) -> some View {
        Text(Duration.seconds(max(0, Int(seconds))).formatted(.time(pattern: .minuteSecond)))
            .expFont(.footnote, weight: .medium)
            .monospacedDigit()
            .fixedSize()
    }

    private func capsule(@ViewBuilder content: () -> some View) -> some View {
        content()
            .padding(.horizontal, 13)
            .frame(minHeight: 48)
            .glassEffect(.regular, in: .capsule)
    }

    private func roundButton(
        _ title: String, icon: String, tint: Color? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(tint == nil ? Color.primary : .white)
                .frame(width: 48, height: 48)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(tint.map { .regular.tint($0).interactive() } ?? .regular.interactive(), in: .circle)
        .accessibilityLabel(title)
    }

    private func discardRecording() {
        stopPlayback()
        stopRecording()
        pendingAudio = nil
        recordedDuration = 0
        samples = []
        errorMessage = nil
    }

    private func requestRecording() {
        guard !isRequestingPermission else { return }
        errorMessage = nil
        needsSettings = false
        isRequestingPermission = true
        Task { @MainActor in
            defer { isRequestingPermission = false }
            let allowed = await AVAudioApplication.requestRecordPermission()
            guard isVisible else { return }
            guard allowed else {
                errorMessage = "Разрешите микрофон в настройках ExpCalc."
                needsSettings = true
                return
            }
            startRecording()
        }
    }

    private func startRecording() {
        stopPlayback()
        let session = AVAudioSession.sharedInstance()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("m4a")
        do {
            try session.setCategory(.record, mode: .default)
            try session.setActive(true)
            let candidate = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 96_000
            ])
            candidate.isMeteringEnabled = true
            guard candidate.record(forDuration: 120) else {
                throw CocoaError(.fileWriteUnknown)
            }
            pendingAudio = nil
            samples = []
            recorder = candidate
            startedAt = Date()
        } catch {
            try? FileManager.default.removeItem(at: url)
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            errorMessage = "Не удалось начать запись. Проверьте микрофон и попробуйте снова."
        }
    }

    private func finishRecording() {
        guard let recorder, let startedAt else { return }
        let duration = Date().timeIntervalSince(startedAt)
        let url = recorder.url
        stopRecording(removeFile: false)
        defer { try? FileManager.default.removeItem(at: url) }
        if duration < 0.5 {
            errorMessage = "Запись слишком короткая. Назовите продукты и попробуйте ещё раз."
            return
        }
        guard let audio = try? Data(contentsOf: url), !audio.isEmpty else {
            errorMessage = "Не удалось прочитать запись. Запишите её заново."
            return
        }
        pendingAudio = audio
        recordedDuration = duration
    }

    private func stopRecording(removeFile: Bool = true) {
        guard let recorder else { return }
        recorder.stop()
        if removeFile { try? FileManager.default.removeItem(at: recorder.url) }
        self.recorder = nil
        startedAt = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func sendRecording() {
        guard let pendingAudio, upload == nil else { return }
        stopPlayback()
        errorMessage = nil
        upload = Task { @MainActor in
            defer { upload = nil }
            do {
                try await onRecording(pendingAudio, "audio/mp4")
                try Task.checkCancellation()
                self.pendingAudio = nil
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    private func togglePlayback() {
        if let player, player.isPlaying {
            playback?.cancel()
            playback = nil
            player.pause()
            return
        }
        guard let pendingAudio else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback)
            try session.setActive(true)
            let recording = try player ?? AVAudioPlayer(data: pendingAudio)
            guard recording.play() else { throw CocoaError(.fileReadUnknown) }
            player = recording
            playback = Task { @MainActor in
                do { try await Task.sleep(for: .seconds(recording.duration - recording.currentTime)) }
                catch { return }
                stopPlayback()
            }
        } catch {
            stopPlayback()
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            errorMessage = "Не удалось воспроизвести запись."
        }
    }

    private func stopPlayback() {
        guard let player else { return }
        playback?.cancel()
        playback = nil
        player.stop()
        self.player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

private struct VoiceWaveform: View {
    let levels: [CGFloat]
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let stride: CGFloat = 4
            let count = min(28, Int(size.width / stride))
            guard count > 0 else { return }
            let visible = levels.suffix(count)
            let baseline = count - visible.count
            for index in 0..<count {
                let level = index < baseline ? 0 : visible[visible.startIndex + index - baseline]
                let height = 3 + (size.height - 3) * level
                let bar = CGRect(
                    x: CGFloat(index) * stride,
                    y: (size.height - height) / 2,
                    width: 2,
                    height: height
                )
                context.fill(Path(roundedRect: bar, cornerRadius: 1), with: .color(tint.opacity(level == 0 ? 0.24 : 0.9)))
            }
        }
        .frame(height: 24)
        .accessibilityHidden(true)
    }
}
