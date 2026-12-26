import ExpotionDesign
import SwiftUI

/// Measure at the actual sheet width with the same font that draws the label.
/// This also gives VoiceOver the full text bounds when Bold Text is enabled.
struct MealTextLabel: UIViewRepresentable {
    enum Role { case heading, explanation, calories }

    let text: String
    var role: Role = .explanation
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.expUsesLargeLayout) private var large
    @Environment(\.legibilityWeight) private var weight

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        let bold = weight == .bold
        let normal: UIFont.Weight = bold ? .semibold : .regular
        switch role {
        case .heading:
            label.font = .systemFont(ofSize: ExpTextStyle.title2.size(at: size), weight: bold ? .bold : .semibold)
        case .explanation:
            label.font = .systemFont(ofSize: ExpTextStyle.subheadline.size(at: size), weight: normal)
        case .calories:
            label.font = .monospacedDigitSystemFont(ofSize: ExpTextStyle.caption.size(at: size), weight: normal)
        }
        label.text = text
        label.textAlignment = large || role == .calories ? .natural : .center
        label.textColor = role == .heading ? .label : .secondaryLabel
        label.accessibilityTraits = role == .heading ? [.staticText, .header] : .staticText
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: ceil(fitted.height))
    }
}
