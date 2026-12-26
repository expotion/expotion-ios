import SwiftUI

struct BarcodeLoadingIndicator: View {
    var body: some View {
        ProgressView()
            .controlSize(.large)
            .tint(.white)
            .padding(14)
            .background(.black.opacity(0.8), in: .circle)
            .glassEffect(.regular.tint(.black.opacity(0.45)), in: .circle)
            .environment(\.colorScheme, .dark)
            .accessibilityLabel(L("Поиск продукта по штрихкоду"))
    }
}

struct BarcodeCameraOverlay: View {
    let onCode: (String, LabelNutrition) -> Void
    let onNutrition: (LabelNutrition) -> Void
    let onName: ((String) -> Void)?
    var ignoredCode: String? = nil
    @State private var scan = PackageScan()
    let onBack: () -> Void
    let onManual: () -> Void
    var resolving = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private var readout: PackageReadout? {
        guard !resolving, scan.nutrition.hasValues || (onName != nil && !scan.names.isEmpty) else { return nil }
        return PackageReadout(scan: scan, apply: onNutrition, selectName: onName)
    }

    var body: some View {
        GeometryReader { geometry in
            let width = max(0, min(620, geometry.size.width - 24))
            let height = typeSize.isAccessibilitySize
                ? max(0, geometry.size.height - 16)
                : min(geometry.size.height * 0.62, width * 4 / 3)
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.22)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onBack)
                    .accessibilityHidden(true)
                    .transition(.opacity)
                BarcodeCaptureView(
                    onCode: { onCode($0, scan.nutrition) }, onBack: onBack, onManual: onManual,
                    resolving: resolving, onLines: { lines in
                        guard !resolving else { return }
                        scan.receive(lines)
                    }, ignoredCode: ignoredCode, readout: readout
                )
                    .frame(width: width, height: height)
                    #if DEBUG && targetEnvironment(simulator)
                    .onAppear {
                        if ProcessInfo.processInfo.arguments.contains("-labelFixture") {
                            let lines = ["На 100 г", "Калорийность 245 ккал", "Белки 10 г", "Жиры 5 г", "Углеводы 40 г"]
                            scan.receive(lines)
                            scan.receive(lines)
                        }
                    }
                    #endif
                    .clipShape(.rect(cornerRadius: 28))
                    .shadow(color: .black.opacity(0.24), radius: 22, y: 7)
                    .padding(.bottom, 8)
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                    .accessibilityAction(.escape, onBack)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
    }
}
