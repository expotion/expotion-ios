import ExpotionDesign
import SwiftUI
import UIKit

private struct OpenRecordSwipeKey: EnvironmentKey {
    static let defaultValue: Binding<RecordDeletionUndo.ID?>? = nil
}

private extension RecordDeletionUndo.ID {
    var allowsFullSwipe: Bool {
        if case .meal = self { return true }
        return false
    }
}

extension View {
    @ViewBuilder
    func recordSwipeContainer() -> some View {
        if #available(iOS 27, *) {
            swipeActionsContainer()
        } else {
            modifier(RecordSwipeContainer())
        }
    }

    @ViewBuilder
    func recordSwipeDelete(
        _ id: RecordDeletionUndo.ID,
        radius: CGFloat,
        onPresentationChanged: @escaping (Bool) -> Void = { _ in },
        action: @escaping () -> Void
    ) -> some View {
        if #available(iOS 27, *) {
            swipeActions(edge: .trailing, allowsFullSwipe: id.allowsFullSwipe) {
                Button(L("Удалить"), systemImage: "trash", role: .destructive, action: action)
            } onPresentationChanged: { presented in
                onPresentationChanged(presented)
            }
        } else {
            modifier(RecordSwipeDelete(id: id, radius: radius, delete: action, onPresentationChanged: onPresentationChanged))
        }
    }
}

private struct RecordSwipeContainer: ViewModifier {
    @State private var openRow: RecordDeletionUndo.ID?

    func body(content: Content) -> some View {
        content
            .environment(\.openRecordSwipe, $openRow)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { oldValue, newValue in
                if abs(oldValue - newValue) > 1 { openRow = nil }
            }
    }
}

private extension EnvironmentValues {
    var openRecordSwipe: Binding<RecordDeletionUndo.ID?>? {
        get { self[OpenRecordSwipeKey.self] }
        set { self[OpenRecordSwipeKey.self] = newValue }
    }
}

private struct RecordSwipeDelete: ViewModifier {
    @Environment(\.openRecordSwipe) private var openRow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rowWidth: CGFloat = 0
    @State private var offset: CGFloat?
    @State private var initialOffset: CGFloat = 0

    let id: RecordDeletionUndo.ID
    let radius: CGFloat
    let delete: () -> Void
    let onPresentationChanged: (Bool) -> Void

    private let actionWidth: CGFloat = 74
    private let fullSwipeFraction: CGFloat = 0.65
    private let animationDuration: TimeInterval = 0.18
    private var isOpen: Bool { openRow?.wrappedValue == id }
    private var reveal: CGFloat { offset ?? (isOpen ? actionWidth : 0) }
    private var animation: Animation? { reduceMotion ? nil : .easeOut(duration: animationDuration) }

    func body(content: Content) -> some View {
        content
            .accessibilityAction(named: Text(L("Удалить")), remove)
            .offset(x: -reveal)
            .overlay {
                if isOpen {
                    Color.clear
                        .contentShape(Rectangle())
                        .padding(.trailing, reveal)
                        .onTapGesture { openRow?.wrappedValue = nil }
                        .accessibilityHidden(true)
                }
            }
            .background(alignment: .trailing) {
                if reveal > 0 {
                    Button(role: .destructive, action: remove) {
                        ExpSymbol("trash.fill", weight: .semibold)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Удалить"))
                    .accessibilityHidden(!isOpen)
                    .frame(width: reveal)
                    .background(Color(uiColor: .systemRed), in: .rect(cornerRadius: radius))
                    .allowsHitTesting(isOpen)
                }
            }
            .contentShape(Rectangle())
            .clipped()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                if id.allowsFullSwipe { rowWidth = width }
            }
            .gesture(ExpRowPan(isOpen: isOpen, update: update))
            .onChange(of: isOpen) { _, presented in onPresentationChanged(presented) }
            .animation(animation, value: isOpen)
            .onDisappear {
                if isOpen { openRow?.wrappedValue = nil }
            }
    }

    private func update(_ state: UIGestureRecognizer.State, translation: CGFloat) {
        switch state {
        case .began:
            initialOffset = isOpen ? actionWidth : 0
            if !isOpen { openRow?.wrappedValue = nil }
            offset = initialOffset
        case .changed:
            offset = min(max(actionWidth, rowWidth), max(0, initialOffset - translation))
        case .ended:
            if id.allowsFullSwipe, rowWidth > 0, initialOffset - translation >= rowWidth * fullSwipeFraction {
                offset = nil
                remove()
                return
            }
            withAnimation(animation) {
                openRow?.wrappedValue = reveal >= actionWidth / 2 ? id : nil
                offset = nil
            }
        case .cancelled, .failed:
            withAnimation(animation) { offset = nil }
        default:
            break
        }
    }

    private func remove() {
        openRow?.wrappedValue = nil
        delete()
    }
}
