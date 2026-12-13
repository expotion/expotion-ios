import Foundation

private let scientificNotationThreshold = 10_000_000.0

func diaryNumber(_ value: Double, digits: ClosedRange<Int> = 0...1) -> String {
    guard value.isFinite else { return "—" }
    let format = FloatingPointFormatStyle<Double>.number
    if abs(value) >= scientificNotationThreshold {
        return value.formatted(format.notation(.scientific).precision(.significantDigits(3)))
    }
    return value.formatted(format.precision(.fractionLength(digits)))
}

func diaryPercent(_ ratio: Double) -> String {
    guard ratio.isFinite else { return "—" }
    // Compare in ratio units so scaling a huge percentage cannot overflow Double.
    if abs(ratio) >= scientificNotationThreshold / 100 {
        return ratio.formatted(.percent.notation(.scientific).precision(.significantDigits(3)))
    }
    return ratio.formatted(.percent.precision(.fractionLength(0)))
}
