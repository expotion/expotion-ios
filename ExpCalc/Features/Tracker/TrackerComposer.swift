import ExpotionDesign
import SwiftUI

struct TrackerComposer<Field: View>: View {
    @Environment(\.featureAccess) private var features
    @Environment(\.expUsesLargeLayout) private var large
    var identifierPrefix = "tracker"
    var fadesAtKeyboard = false
    var isSearchShortcut = false
    var showsQuickActions = true
    var createProduct: (() -> Void)? = nil
    var opensMenuOnEntry = false
    let select: (TrackerQuickAction) -> Void
    @ViewBuilder let field: () -> Field

    @State private var isMenuOpen = false
    @State private var openedInitialMenu = false
    @State private var pendingAction: TrackerQuickAction?

    private let controlSize = ExpCalcStyle.searchControlSize

    private var hasMenuActions: Bool {
        features.weight || features.recipes || features.products || features.voice || features.barcode
    }

    private var needsActionRow: Bool {
        large && !isSearchShortcut && ((showsQuickActions && hasMenuActions) || (features.products && createProduct != nil))
    }

    var body: some View {
        GlassEffectContainer(spacing: ExpCalcStyle.composerSpacing) {
            if needsActionRow {
                // Keep the entire input row for text, even when all shortcuts are enabled.
                VStack(spacing: ExpCalcStyle.composerSpacing) {
                    input(includesScanner: false)
                    HStack(spacing: 20) {
                        if showsQuickActions && hasMenuActions { menu }
                        if features.barcode { scanner.glassEffect(.regular.interactive(), in: .circle) }
                        trailingAction
                    }
                }
            } else {
                HStack(spacing: ExpCalcStyle.composerSpacing) {
                    if showsQuickActions && hasMenuActions { menu }
                    input(includesScanner: features.barcode)
                    trailingAction
                }
            }
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: ExpCalcStyle.composerMaximumWidth)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(alignment: .bottom) {
            ExpComposerBackdrop(fadesAtKeyboard: fadesAtKeyboard)
        }
    }

    private func input(includesScanner: Bool) -> some View {
        HStack(spacing: 0) {
            field().frame(maxWidth: .infinity, alignment: .leading)
            if includesScanner { scanner }
        }
        .padding(.leading, 14)
        .padding(.trailing, includesScanner ? 2 : 14)
        .frame(minHeight: controlSize)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private var scanner: some View {
        Button { select(.barcode) } label: {
            ExpSymbol("barcode.viewfinder", size: 19, weight: .medium)
                .frame(width: ExpCalcStyle.minimumTapSize, height: controlSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Открыть камеру для сканирования штрихкода"))
        .accessibilityIdentifier("\(identifierPrefix).openScanner")
    }

    private var menu: some View {
        Button { isMenuOpen = true } label: { icon("ellipsis") }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(L("Действия"))
            .accessibilityIdentifier("\(identifierPrefix).menu")
            .onAppear {
                guard opensMenuOnEntry, !openedInitialMenu else { return }
                openedInitialMenu = true
                isMenuOpen = true
            }
            .popover(isPresented: $isMenuOpen, arrowEdge: .bottom) {
                TrackerQuickActionMenu { action in
                    pendingAction = action
                    isMenuOpen = false
                }
                .presentationCompactAdaptation(large ? .sheet : .popover)
                .onDisappear(perform: runPendingAction)
            }
    }

    @ViewBuilder
    private var trailingAction: some View {
        if features.products, let createProduct {
            Button(action: createProduct) { icon("plus") }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(L("Создать продукт"))
                .accessibilityIdentifier("\(identifierPrefix).plus")
        } else if showsQuickActions && features.voice {
            Button { select(.voice) } label: { icon("mic") }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(L("Заполнить голосом"))
                .accessibilityIdentifier("\(identifierPrefix).voice")
        }
    }

    private func runPendingAction() {
        guard let pendingAction else { return }
        self.pendingAction = nil
        select(pendingAction)
    }

    private func icon(_ name: String) -> some View {
        ExpSymbol(name, size: 21, weight: .medium)
            .frame(width: controlSize, height: controlSize)
            .contentShape(Circle())
    }
}
