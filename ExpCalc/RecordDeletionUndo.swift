import SwiftUI

@MainActor
@Observable
final class RecordDeletionUndo {
    enum ID: Hashable {
        case meal(String)
        case weight(String)
        case water(UUID)
    }

    struct Banner {
        let title: String
        let deadline: Date
        let interval: TimeInterval
    }

    private var pending: [ID: () async throws -> Void] = [:]
    // Keep saved deletions hidden from diary and chart snapshots until the session ends.
    private var hidden: Set<ID> = []
    private var timer: Task<Void, Never>?
    private let duration: Duration
    private(set) var banner: Banner?
    private(set) var failure: String?

    init(duration: Duration = .seconds(5)) {
        self.duration = duration
    }

    func isHidden(_ id: ID) -> Bool {
        hidden.contains(id)
    }

    func schedule(_ id: ID, title: String, commit: @escaping () async throws -> Void) {
        guard hidden.insert(id).inserted else { return }
        pending[id] = commit
        let seconds = duration.components
        let interval = Double(seconds.seconds) + Double(seconds.attoseconds) / 1e18
        let deadline = Date.now.addingTimeInterval(interval)
        banner = Banner(title: pending.count == 1 ? title : "Удалено записей: \(pending.count)", deadline: deadline, interval: interval)
        timer?.cancel()
        timer = Task {
            do { try await Task.sleep(for: duration) }
            catch { return }
            await commitPending()
        }
    }

    func undo() {
        timer?.cancel()
        timer = nil
        hidden.subtract(pending.keys)
        pending.removeAll()
        banner = nil
    }

    func dismissFailure() {
        failure = nil
    }

    private func commitPending() async {
        let deletions = pending
        pending.removeAll()
        banner = nil
        timer = nil
        for (id, commit) in deletions {
            do {
                try await commit()
            } catch {
                hidden.remove(id)
                failure = error.localizedDescription
            }
        }
    }
}

private struct RecordDeletionUndoOverlay: ViewModifier {
    @Environment(RecordDeletionUndo.self) private var undo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let bottomPadding: CGFloat
    let isEnabled: Bool

    private let bannerShape = RoundedRectangle(cornerRadius: 20, style: .continuous)

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            Group {
                if isEnabled, let banner = undo.banner {
                    HStack(spacing: 12) {
                        TimelineView(.periodic(from: .now, by: reduceMotion ? 1 : 1.0 / 30)) { context in
                            let remaining = max(0, banner.deadline.timeIntervalSince(context.date))
                            let fraction = banner.interval > 0 ? min(1, remaining / banner.interval) : 0
                            ZStack {
                                Circle().strokeBorder(.white.opacity(0.22), lineWidth: 2)
                                Circle().trim(from: 0, to: fraction)
                                    .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                Text(Int(ceil(remaining)).formatted())
                                    .expFont(.caption2, weight: .semibold)
                                    .monospacedDigit()
                            }
                            .frame(width: 32, height: 32)
                            .accessibilityHidden(true)
                        }
                        Text(banner.title)
                            .expFont(.subheadline, weight: .semibold)
                        Spacer(minLength: 0)
                        Button(action: undo.undo) {
                            Text("Отменить")
                                .expFont(.caption, weight: .semibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .overlay {
                                    Capsule().strokeBorder(ExpCalcStyle.green, lineWidth: 1.5)
                                }
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("recordDeletion.undo")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                } else if isEnabled, let failure = undo.failure {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Не удалось удалить запись").expFont(.subheadline, weight: .semibold)
                            Text(failure).expFont(.caption).foregroundStyle(.white.opacity(0.78))
                        }
                        Spacer(minLength: 0)
                        ExpIconButton(title: "Закрыть", icon: "xmark", color: .white, action: undo.dismissFailure)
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

extension View {
    @ViewBuilder
    func recordSwipeContainer() -> some View {
        if #available(iOS 27, *) { swipeActionsContainer() }
        else { self }
    }

    @ViewBuilder
    func recordSwipeDelete(_ action: @escaping () -> Void) -> some View {
        if #available(iOS 27, *) {
            swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button("Удалить", systemImage: "trash", role: .destructive, action: action)
            }
        } else {
            contextMenu {
                Button("Удалить", systemImage: "trash", role: .destructive, action: action)
            }
        }
    }
}
