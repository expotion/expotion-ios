import SwiftUI

enum TrackerQuickAction {
    case weight, recipe, product, voice, barcode
}

struct TrackerComposer<Field: View>: View {
    var identifierPrefix = "tracker"
    var fadesAtKeyboard = false
    var showsQuickActions = true
    var opensMenuOnEntry = false
    let select: (TrackerQuickAction) -> Void
    @ViewBuilder let field: () -> Field

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isMenuOpen = false
    @State private var openedInitialMenu = false
    @State private var pendingAction: TrackerQuickAction?

    private let controlSize = ExpCalcStyle.searchControlSize
    private let backdropHeight: CGFloat = 126

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if showsQuickActions {
                    Button { isMenuOpen = true } label: { icon("ellipsis") }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .accessibilityLabel("Действия")
                        .accessibilityIdentifier("\(identifierPrefix).menu")
                        .onAppear {
                            guard opensMenuOnEntry, !openedInitialMenu else { return }
                            openedInitialMenu = true
                            isMenuOpen = true
                        }
                        .popover(isPresented: $isMenuOpen, arrowEdge: .bottom) {
                            quickActions
                                .presentationCompactAdaptation(.popover)
                                .onDisappear(perform: runPendingAction)
                        }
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

    private var quickActions: some View {
        ViewThatFits(in: .vertical) {
            actionRows
            ScrollView {
                actionRows
            }
        }
        .frame(width: typeSize.isAccessibilitySize ? 280 : 258)
    }

    private var actionRows: some View {
        VStack(spacing: 0) {
            actionRow("Записать вес", icon: "scalemass", action: .weight)
            Divider().padding(.horizontal, 14).padding(.vertical, 5)
            actionRow("Создать блюдо", icon: "book.closed", action: .recipe)
            actionRow("Создать продукт", icon: "carrot", action: .product)
            actionRow("Заполнить голосом", icon: "mic", action: .voice)
            actionRow("Отсканировать штрихкод", icon: "barcode.viewfinder", action: .barcode)
        }
        .padding(8)
    }

    private func actionRow(_ title: String, icon: String, action: TrackerQuickAction) -> some View {
        Button {
            pendingAction = action
            isMenuOpen = false
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .frame(width: 26)
                    .accessibilityIdentifier(icon)
                Text(title)
                    .expFont(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 51, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func runPendingAction() {
        guard let pendingAction else { return }
        self.pendingAction = nil
        select(pendingAction)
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
