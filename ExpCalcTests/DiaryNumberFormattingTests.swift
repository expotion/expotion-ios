import Foundation
import Testing
@testable import ExpCalc

struct DiaryNumberFormattingTests {
    @Test func normalValuesKeepLocalizedPrecision() {
        #expect(diaryNumber(413.6, digits: 0...0) == 414.0.formatted(.number))
        #expect(diaryNumber(12, digits: 1...1) == 12.0.formatted(.number.precision(.fractionLength(1))))
        #expect(diaryPercent(0.658) == 0.66.formatted(.percent.precision(.fractionLength(0))))
    }

    @Test func thresholdAppliesToDisplayedValue() {
        #expect(diaryNumber(9_999_999) == 9_999_999.0.formatted(.number))
        #expect(diaryPercent(99_999.99) == 99_999.99.formatted(.percent.precision(.fractionLength(0))))
        #expect(diaryNumber(10_000_000) == 1e7.formatted(.number.notation(.scientific).precision(.significantDigits(3))))
        #expect(diaryPercent(100_000) == 1e5.formatted(.percent.notation(.scientific).precision(.significantDigits(3))))
    }

    @Test func hugeTotalsAndPercentagesStayCompact() {
        #expect(diaryNumber(7.341e54) == 7.34e54.formatted(.number.notation(.scientific).precision(.significantDigits(3))))
        #expect(diaryPercent(7.341e52) == 7.34e52.formatted(.percent.notation(.scientific).precision(.significantDigits(3))))
        #expect(diaryPercent(.greatestFiniteMagnitude).count < 20)
        #expect(diaryPercent(.infinity) == "—")
        #expect(diaryPercent(.nan) == "—")
    }
}
