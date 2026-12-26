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
    var readout: PackageReadout? = nil

    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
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
            VStack(spacing: 0) {
                cameraHeader
                // Keep both control bars clear of long camera errors and OCR results.
                // Only scroll when necessary so the preview still receives focus taps.
                ViewThatFits(in: .vertical) {
                    feedback.fixedSize(horizontal: false, vertical: true)
                    ScrollView { feedback }
                        .scrollBounceBehavior(.basedOnSize)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: readout == nil ? .center : .bottom)
                if access.isReady { cameraControls }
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

    private var cameraHeader: some View {
        HStack(alignment: .top, spacing: 8) {
            ExpIconButton(title: L("Назад"), icon: "chevron.left", action: onBack)
                .accessibilityIdentifier("barcode.camera.back")
            Spacer(minLength: 0)
            Button(action: onManual) {
                HStack(spacing: 6) {
                    if !typeSize.isAccessibilitySize {
                        ExpSymbol("pencil", size: 16).accessibilityHidden(true)
                    }
                    Text(L("Ручной ввод"))
                        .expFont(.subheadline, weight: .semibold)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .frame(minHeight: 44)
                .contentShape(.rect(cornerRadius: 22))
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
            .accessibilityIdentifier("barcode.camera.manual")
        }
        .padding(12)
    }

    private var cameraControls: some View {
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

    private var feedback: some View {
        VStack(spacing: 12) {
            cameraMessage
            readout
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 12)
        .padding(.bottom, access.isReady ? 0 : 12)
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
            .fixedSize(horizontal: false, vertical: true)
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
                .fixedSize()
                .padding(typeSize.isAccessibilitySize ? 10 : 2)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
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
