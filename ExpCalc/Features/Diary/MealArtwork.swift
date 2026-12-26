import SwiftUI

struct MealArtwork: View {
    let meal: MealType
    let tap: Tap
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Tap: Equatable {
        private let id = UUID()
        let rare: Bool

        static func roll(_ value: Int = Int.random(in: 0..<100)) -> Self {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-expotionPreviewMealXP") {
                return Tap(rare: true)
            }
            #endif
            return Tap(rare: value == 0)
        }
    }

    var body: some View {
        let name = "Meal-" + meal.rawValue
        Color.clear.frame(width: 34, height: 34)
            .keyframeAnimator(initialValue: 0.0, trigger: tap) { [reduceMotion, meal, tap] view, time in
                view.overlay(alignment: .bottom) {
                    let t = reduceMotion ? 0 : time
                    let opticalScale = meal == .snack ? 32.0 / 34.0 : 1.0
                    let size = opticalScale * (1 + 0.055 * Self.pulse(t, peak: 145))
                    Image(name).resizable()
                        .overlay {
                            if t > 0 && t < 365 {
                                Image(name + "-pulse").resizable().opacity(Self.pulse(t, peak: 155))
                            }
                        }
                        .frame(width: 34, height: meal == .lunch ? 42.5 : 34)
                        .scaleEffect(size, anchor: .init(x: 0.5, y: meal == .lunch ? 0.6 : 0.5))
                }.background {
                    if tap.rare && !reduceMotion && time > 130 && time < 1024 {
                        ForEach(0..<3, id: \.self) { i in
                            Self.orb(i, time: time)
                        }
                    }
                }
            } keyframes: { _ in
                LinearKeyframe(0, duration: 0)
                LinearKeyframe(tap.rare ? 1024 : 365, duration: reduceMotion ? 0 : (tap.rare ? 1.024 : 0.365))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private nonisolated static func pulse(_ t: Double, peak: Double) -> Double {
        guard t > 0, t < 365 else { return 0 }
        let progress = t < peak ? t / peak : (365 - t) / (365 - peak)
        return 0.5 - 0.5 * cos(.pi * progress)
    }

    private nonisolated static func orb(_ i: Int, time: Double) -> some View {
        let q = min(1, max(0, (time - 130 - 62 * Double(i)) / 770))
        let x = [-26.0, 1, 24][i] * (1 - pow(1 - q, 3))
        let y = -[30.0, 45, 34][i] * (1 - pow(1 - q, 2)) + 7 * pow(q, 4)
        let fade = 0.5 + 0.5 * cos(.pi * max(0, (q - 0.65) / 0.35))
        let size = [0.9, 1.14, 0.77][i] * (1 - pow(max(0, 1 - q * 3.1), 3)) * fade
        return Image("Meal-XP").resizable()
            .overlay { Image("Meal-XP-warm").resizable().opacity(sin(.pi * q)) }
            .frame(width: 10, height: 10)
            .scaleEffect(size)
            .offset(x: x, y: y)
    }
}
