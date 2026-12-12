import SwiftUI

public struct ExpComposerBackdrop: View {
    let fadesAtKeyboard: Bool
    private let backdropHeight: CGFloat = 126

    public init(fadesAtKeyboard: Bool) {
        self.fadesAtKeyboard = fadesAtKeyboard
    }

    public var body: some View {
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
}
