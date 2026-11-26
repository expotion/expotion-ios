import SwiftUI
import Testing
@testable import ExpCalc

struct TypographyTests {
    @Test func compactListUsesReferenceSizes() {
        #expect(ExpTextStyle.headline.size(at: .xSmall) == 16)
        #expect(ExpTextStyle.subheadline.size(at: .xSmall) == 15)
        #expect(ExpTextStyle.footnote.size(at: .xSmall) == 14)
    }

    @Test(arguments: [ExpTextStyle.headline, .subheadline, .footnote, .calorieTotal])
    func textGrowsAtEachSystemSize(style: ExpTextStyle) {
        let sizes = DynamicTypeSize.allCases.sorted().map { style.size(at: $0) }
        #expect(zip(sizes, sizes.dropFirst()).allSatisfy { $0 < $1 })
    }
}
