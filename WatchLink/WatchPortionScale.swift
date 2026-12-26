#if os(watchOS) || DEBUG
import Foundation

/// One scale for the Crown, step buttons and VoiceOver. Only grams go to the diary.
struct WatchPortionScale {
    static let limits = 0.01...100_000.0
    let unitWeight: Double
    let step: Double
    let lower: Double
    let upper: Double

    /// Only a manual edit carries across products. A spoken count must be
    /// resolved against the new product, even when it has no matching serving.
    static func resolvedWeight(edited: Double?, original: WatchFood,
                               choice: WatchChoice?, details: WatchChoice?) -> Double? {
        if let edited { return edited }
        if choice == nil, let grams = original.grams { return grams }
        if let details { return details.grams }
        return choice?.grams
    }

    init(_ serving: WatchServing?) {
        if let serving, Self.limits.contains(serving.grams) {
            unitWeight = serving.grams
            step = 0.5
        } else {
            unitWeight = 1
            step = 1
        }
        lower = max(step, ceil(Self.limits.lowerBound / unitWeight / step) * step)
        upper = floor(Self.limits.upperBound / unitWeight / step) * step
    }

    func grams(for count: Double) -> Double {
        let weight = min(upper, max(lower, count)) * unitWeight
        return min(Self.limits.upperBound, (weight * 100).rounded() / 100)
    }

    func count(for grams: Double) -> Double {
        let value = grams / unitWeight
        // Fractions of a gram may be rounded in the diary. Avoid carrying that
        // rounding error into each subsequent press of the half-serving button.
        return step == 1 ? value : (value / step).rounded() * step
    }

    /// Keep a spoken or edited amount when it maps to whole or half servings.
    /// An implicit 100 g placeholder should not turn into multiple servings.
    func startingGrams(previous: Double?) -> Double {
        guard let previous, Self.limits.contains(previous) else { return grams(for: 1) }
        let nearest = grams(for: count(for: previous))
        return abs(nearest - previous) <= 0.005 ? nearest : grams(for: 1)
    }
}
#endif
