import ExpotionDesign
import SwiftUI

private struct RecordDeletionUndoOverlay: ViewModifier {
    @Environment(RecordDeletionUndo.self) private var undo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.expUsesLargeLayout) private var large
    @AccessibilityFocusState(for: .voiceOver) private var undoFocused: Bool
    let bottomPadding: CGFloat
    let isEnabled: Bool

    private let bannerShape = RoundedRectangle(cornerRadius: ExpCalcStyle.largeCardRadius, style: .continuous)

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            Group {
                if isEnabled, let banner = undo.banner {
                    let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                                       : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        HStack(spacing: 12) {
                            ExpCountdownRing(deadline: banner.deadline, interval: banner.interval)
                            Text(banner.title)
                                .expFont(.subheadline, weight: .semibold)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Button(action: undo.undo) {
                            Text(L("Отменить"))
                                .expFont(.caption, weight: .semibold)
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 10)
                                .padding(.vertical, large ? 8 : 4)
                                .frame(maxWidth: large ? .infinity : nil)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 22).strokeBorder(ExpCalcStyle.green, lineWidth: 1.5)
                                }
                                .frame(minWidth: ExpCalcStyle.minimumTapSize, minHeight: ExpCalcStyle.minimumTapSize)
                                .contentShape(Rectangle())
                        }
                        .layoutPriority(1)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("recordDeletion.undo")
                        .accessibilityValue(banner.title)
                        .accessibilityFocused($undoFocused)
                        .onChange(of: banner.deadline, initial: true) { undoFocused = true }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, large ? 12 : 6)
                } else if isEnabled, let failure = undo.failure {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L("Не удалось удалить запись")).expFont(.subheadline, weight: .semibold)
                            Text(failure).expFont(.caption).foregroundStyle(.white.opacity(0.78))
                        }
                        Spacer(minLength: 0)
                        ExpIconButton(title: L("Закрыть"), icon: "xmark", color: .white, action: undo.dismissFailure)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: 460)
            .background(.black.opacity(0.8), in: bannerShape)
            .glassEffect(.regular.tint(.black.opacity(0.45)), in: bannerShape)
            .background {
                bannerShape
                    .fill(.black.opacity(0.32))
                    .blur(radius: 13)
                    .offset(y: 7)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .environment(\.colorScheme, .dark)
            .padding(.horizontal, 16)
            .padding(.bottom, bottomPadding)
            .transition(.opacity.combined(with: .offset(y: reduceMotion ? 0 : 12)))
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: undo.banner != nil || undo.failure != nil)
    }
}

extension View {
    func recordDeletionUndoBanner(bottomPadding: CGFloat = 8, isEnabled: Bool = true) -> some View {
        modifier(RecordDeletionUndoOverlay(bottomPadding: bottomPadding, isEnabled: isEnabled))
    }
}
