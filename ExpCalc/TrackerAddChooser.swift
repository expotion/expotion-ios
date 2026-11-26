import SwiftUI
import UIKit

struct TrackerAddChooser: View {
    let addButtonCenterY: CGFloat?
    let select: (TrackerQuickAction) -> Void
    let search: () -> Void
    let close: () -> Void
    @State private var contentBottomY: CGFloat?

    private let actionHeight = ExpCalcStyle.addButtonSize

    private var actionBottomPadding: CGFloat {
        guard let addButtonCenterY, let contentBottomY else { return 36 }
        return max(6, contentBottomY - addButtonCenterY - actionHeight / 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Добавить")
                        .expFont(.caption, weight: .semibold)
                        .foregroundStyle(.secondary)
                    Text("Что записываем?")
                        .expFont(.title2, weight: .semibold)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer()
                ExpIconButton(title: "Закрыть", icon: "xmark", action: close)
            }

            ScrollView {
                VStack(spacing: 10) {
                    option("Вес", "Запись веса на сегодня", "scalemass") { select(.weight) }
                    option("Новое блюдо", "Ингредиенты, общий вес и КБЖУ", "book.closed") { select(.recipe) }
                    option("Новый продукт", "Имя, бренд, КБЖУ на 100 г", "carrot") { select(.product) }
                    option("Голосом", "Расскажи, что съел — ИИ разберёт", "mic") { select(.voice) }
                    option("Штрихкод", "Отсканировать упаковку", "barcode.viewfinder") { select(.barcode) }
                        .padding(.top, 10)
                }
                .padding(.bottom, 8)
            }

            Button(action: search) {
                Label("Добавить продукт", systemImage: "plus")
                    .expFont(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: actionHeight)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(ExpCalcStyle.green).interactive(), in: .capsule)
            .accessibilityIdentifier("tracker.addProduct")
            .padding(.bottom, actionBottomPadding)
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ScreenFrameReader { contentBottomY = $0.maxY }
        }
    }

    private func option(_ title: String, _ subtitle: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title3)
                    .frame(width: 48, height: 48)
                    .foregroundStyle(.white)
                    .background(ExpCalcStyle.greenGradient, in: .rect(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).expFont(.headline).foregroundStyle(.primary)
                    Text(subtitle).expFont(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 3)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .background(ExpCalcStyle.surface, in: .rect(cornerRadius: ExpCalcStyle.smallCardRadius))
            .contentShape(.rect(cornerRadius: ExpCalcStyle.smallCardRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(subtitle)
    }
}

struct ScreenFrameReader: UIViewRepresentable {
    let onFrame: (CGRect) -> Void

    func makeUIView(context: Context) -> ScreenFrameView {
        let view = ScreenFrameView()
        view.isUserInteractionEnabled = false
        view.onFrame = onFrame
        return view
    }

    func updateUIView(_ view: ScreenFrameView, context: Context) {
        view.onFrame = onFrame
        view.reportFrame()
    }

    final class ScreenFrameView: UIView {
        var onFrame: ((CGRect) -> Void)?
        private var lastFrame: CGRect?

        override func layoutSubviews() {
            super.layoutSubviews()
            reportFrame()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            reportFrame()
        }

        func reportFrame() {
            guard let window, !bounds.isEmpty else { return }
            let frame = window.convert(convert(bounds, to: window), to: window.screen.coordinateSpace)
            guard frame != lastFrame else { return }
            lastFrame = frame
            Task { @MainActor [weak self] in
                guard let self, lastFrame == frame else { return }
                onFrame?(frame)
            }
        }
    }
}
