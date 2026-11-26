import SwiftUI

enum TrackerQuickAction {
    case weight, recipe, product, voice, barcode
}

struct TrackerComposer<Field: View>: View {
    var identifierPrefix = "tracker"
    var fadesAtKeyboard = false
    var showsQuickActions = true
    let select: (TrackerQuickAction) -> Void
    @ViewBuilder let field: () -> Field

    private let controlSize = ExpCalcStyle.searchControlSize
    private let backdropHeight: CGFloat = 126

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if showsQuickActions {
                    Menu {
                        Section {
                            Button("Записать вес", systemImage: "scalemass") { select(.weight) }
                        }
                        Section {
                            Button("Создать блюдо", systemImage: "book.closed") { select(.recipe) }
                            Button("Создать продукт", systemImage: "carrot") { select(.product) }
                            Button("Заполнить голосом", systemImage: "mic") { select(.voice) }
                            Button("Отсканировать штрихкод", systemImage: "barcode.viewfinder") { select(.barcode) }
                        }
                    } label: {
                        icon("ellipsis")
                    }
                    .menuOrder(.fixed)
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel("Действия")
                    .accessibilityIdentifier("\(identifierPrefix).menu")
                }

                HStack(spacing: 0) {
                    field()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button { select(.barcode) } label: {
                        Image(systemName: "barcode.viewfinder")
                            .font(.system(size: 19, weight: .medium))
                            .frame(width: 44, height: controlSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Открыть камеру для сканирования штрихкода")
                    .accessibilityIdentifier("\(identifierPrefix).openScanner")
                }
                .padding(.leading, 14)
                .padding(.trailing, 2)
                .frame(minHeight: controlSize)
                .glassEffect(.regular.interactive(), in: .capsule)

                if showsQuickActions {
                    Button { select(.voice) } label: { icon("mic") }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .accessibilityLabel("Заполнить голосом")
                        .accessibilityIdentifier("\(identifierPrefix).voice")
                }
            }
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: 680)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(alignment: .bottom) {
            Group {
                if fadesAtKeyboard {
                    keyboardBackdrop
                } else {
                    restingBackdrop
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private var restingBackdrop: some View {
        ZStack {
            Rectangle()
                .fill(.regularMaterial)
                .mask {
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black.opacity(0.25), location: 0.3),
                        .init(color: .black.opacity(0.72), location: 0.6),
                        .init(color: .black, location: 0.9)
                    ], startPoint: .top, endPoint: .bottom)
                }
            let gray = Color(uiColor: .systemGray4)
            LinearGradient(stops: [
                .init(color: gray.opacity(0), location: 0),
                .init(color: gray.opacity(0.12), location: 0.28),
                .init(color: gray.opacity(0.35), location: 0.55),
                .init(color: gray.opacity(0.60), location: 0.8),
                .init(color: gray.opacity(0.82), location: 1)
            ], startPoint: .top, endPoint: .bottom)
        }
        .frame(height: backdropHeight)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    private var keyboardBackdrop: some View {
        GeometryReader { geometry in
            let height = max(backdropHeight, geometry.size.height)
            let fieldCenter = 1 - geometry.size.height / 2 / height
            ZStack {
                Rectangle().fill(.regularMaterial)
                Color(uiColor: .systemGray4).opacity(0.42)
            }
            .mask {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0.10),
                    .init(color: .black.opacity(0.18), location: (0.10 + fieldCenter) / 2),
                    .init(color: .black, location: fieldCenter),
                    .init(color: .clear, location: 0.99)
                ], startPoint: .top, endPoint: .bottom)
                .mask {
                    // The docked keyboard exposes the canvas at both rounded corners.
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.06),
                        .init(color: .black, location: 0.94),
                        .init(color: .clear, location: 1)
                    ], startPoint: .leading, endPoint: .trailing)
                }
            }
            .frame(height: height)
            .frame(height: geometry.size.height, alignment: .bottom)
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 21, weight: .medium))
            .frame(width: controlSize, height: controlSize)
            .contentShape(Circle())
    }
}
