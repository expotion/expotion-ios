import Foundation

/// A left swipe starting in a meal row belongs to its delete action.
enum DiarySwipePolicy {
    static let minimumDistance: CGFloat = 15
    private static let horizontalBias: CGFloat = 1.3
    private static let fullDistance: CGFloat = 55
    private static let minimumFlick: CGFloat = 24
    private static let projectedFlick: CGFloat = 100

    static func dayOffset(translation: CGSize, predictedX: CGFloat, startsInMeal: Bool) -> Int? {
        let x = translation.width
        guard abs(x) > abs(translation.height) * horizontalBias else { return nil }
        guard x > 0 || !startsInMeal else { return nil }
        let flick = abs(x) >= minimumFlick && abs(predictedX) >= projectedFlick && x * predictedX > 0
        guard abs(x) >= fullDistance || flick else { return nil }
        return x > 0 ? -1 : 1
    }
}
