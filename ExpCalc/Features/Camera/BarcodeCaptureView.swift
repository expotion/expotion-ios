import ExpotionDesign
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
    @State private var access = CameraAccessModel()
    @State private var scannedCode: String?
    @State private var camera = ScannerControls()

    var body: some View {
        ZStack {
            Color.black
            if access.isReady, scenePhase != .background {
                CameraPreview(
                    controls: camera, ignoredCode: ignoredCode,
                    onRead: receiveCode,
                    onLines: { lines in onLines(lines) },
                    onError: access.reportFailure
                )
                .accessibilityHidden(true)
            }
            cameraMessage
        }
        .overlay(alignment: .top) {
            HStack(spacing: 12) {
                ExpIconButton(title: L("Назад"), icon: "chevron.left", action: onBack)
                    .accessibilityIdentifier("barcode.camera.back")
                Spacer(minLength: 0)
                Button(action: onManual) {
                    Label(L("Ручной ввод"), fixedSymbol: "pencil", size: 16)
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
            if access.isReady {
                HStack {
                    zoomMenu
                    Spacer()
                    ExpIconButton(
                        title: camera.status.torchOn ? L("Выключить фонарик") : L("Включить фонарик"),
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
            if phase == .active { access.refreshAfterSettings() }
        }
        .task { await access.request() }
    }

    @ViewBuilder private var cameraMessage: some View {
        if let cameraProblem = access.message {
            VStack(spacing: 10) {
                Label(cameraProblem, fixedSymbol: "camera")
                    .multilineTextAlignment(.center)
                if access.needsSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                    Button(L("Открыть настройки")) { openURL(url) }
                        .buttonStyle(.glass)
                } else if access.canRetry {
                    Button(L("Подключить камеру снова")) { access.retry() }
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
                Label(L("Сканировать ещё раз"), fixedSymbol: "barcode.viewfinder")
            }
            .buttonStyle(.glass)
            .accessibilityIdentifier("barcode.camera.retry")
        } else if !access.isReady {
            ProgressView(L("Подключаем камеру"))
        }
    }

    private var zoomMenu: some View {
        Menu {
            ForEach(camera.status.zoomOptions, id: \.self) { level in
                Button {
                    camera.worker?.zoom(to: level)
                } label: {
                    if abs(level - camera.status.zoom) < CameraPolicy.zoomSelectionTolerance {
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
        .accessibilityLabel(L("Масштаб"))
        .accessibilityValue(zoomLabel(camera.status.zoom))
        .accessibilityIdentifier("barcode.camera.zoom")
    }

    private func zoomLabel(_ zoom: CGFloat) -> String {
        Double(zoom).formatted(.number.precision(.fractionLength(0...1))) + "×"
    }

    private func receiveCode(_ code: String) {
        guard scannedCode == nil, !resolving else { return }
        scannedCode = code
        onCode(code)
    }

    nonisolated static func normalize(_ raw: String) -> String? {
        BarcodeQuery.exactCode(raw)
    }
}
