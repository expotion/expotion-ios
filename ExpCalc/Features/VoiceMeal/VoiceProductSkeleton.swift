import ExpotionDesign
import SwiftUI

struct VoiceProductSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Capsule().frame(width: 144, height: 14)
            Capsule().frame(width: 93, height: 10)
            Divider()
            Capsule().frame(maxWidth: 236).frame(height: 12)
        }
        .foregroundStyle(.quaternary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mealCard()
        .voiceRecognitionGlow(active: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Определяем продукт"))
    }
}
