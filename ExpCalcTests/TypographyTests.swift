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

    @Test(arguments: [ExpTextStyle.caption2, .caption, .footnote, .subheadline, .body,
                      .headline, .title3, .title2, .largeTitle, .calorieTotal])
    func textGrowsAtEachSystemSize(style: ExpTextStyle) {
        let sizes = DynamicTypeSize.allCases.sorted().map { style.size(at: $0) }
        #expect(zip(sizes, sizes.dropFirst()).allSatisfy { $0 < $1 })
    }

    @MainActor
    @Test(arguments: [DynamicTypeSize.large, .xxxLarge, .accessibility1, .accessibility5])
    func boldTextChangesRenderedWeight(_ size: DynamicTypeSize) throws {
        // A fixed point size can bypass Bold Text. Compare the same glyphs on a white background.
        func ink(_ weight: LegibilityWeight) throws -> Int {
            let line = Text(verbatim: "Вес 123")
                .expFont(.body)
                .fixedSize()
                .foregroundStyle(.black)
                .background(.white)
                .environment(\.dynamicTypeSize, size)
                .environment(\.legibilityWeight, weight)
            let image = try #require(ImageRenderer(content: line).cgImage)
            let width = image.width
            let height = image.height
            let context = try #require(CGContext(data: nil, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            let data = try #require(context.data)
            return UnsafeRawBufferPointer(start: data, count: width * height).reduce(0) { $0 + 255 - Int($1) }
        }
        let standard = try ink(.regular)
        let bold = try ink(.bold)
        #expect(standard > 0)
        #expect(bold > standard)
    }

    @MainActor
    @Test(arguments: [CGFloat(320), 375, 402, 440])
    func wrappedButtonPreservesReadableHeight(width: CGFloat) throws {
        let label = "Знаю свою норму поддержания"
        let contentWidth = width - 40
        let sizes = try DynamicTypeSize.allCases.sorted().map { size in
            let button = ExpPrimaryButton(title: label, action: {})
                .environment(\.expWindowWidth, width)
                .environment(\.dynamicTypeSize, size)
                .environment(\.legibilityWeight, .bold)
            let renderer = ImageRenderer(content: button)
            renderer.proposedSize = ProposedViewSize(width: contentWidth, height: nil)
            return try #require(renderer.uiImage).size
        }
        #expect(sizes.allSatisfy { $0.width <= contentWidth + 1 && $0.height >= 44 })
        let first = try #require(sizes.first)
        let last = try #require(sizes.last)
        #expect(last.height > first.height)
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
