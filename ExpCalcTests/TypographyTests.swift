import ExpotionDesign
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

    @MainActor
    @Test func iconsKeepTheirSizeWithDynamicType() throws {
        for name in ["camera", "barcode.viewfinder", "plus", "chevron.left", "drop"] {
            let sizes = try DynamicTypeSize.allCases.map { typeSize in
                let symbol = ExpSymbol(name, size: 20, weight: .medium)
                    .expFont(.title3)
                    .environment(\.dynamicTypeSize, typeSize)
                return try #require(ImageRenderer(content: symbol).uiImage).size
            }
            #expect(sizes.allSatisfy { $0 == sizes.first && $0.width > 0 })
        }
    }
}
