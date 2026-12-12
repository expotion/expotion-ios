import Foundation

nonisolated enum CameraPolicy {
    static let torchLevel: Float = 0.5
    static let zoomSelectionTolerance: CGFloat = 0.06
    private static let maximumZoom: CGFloat = 4
    private static let zoomSteps: [CGFloat] = [0.5, 1, 2, 3, maximumZoom]
    private static let roundingTolerance: CGFloat = 0.02

    // A virtual camera reports hardware zoom factors relative to its widest lens.
    static func zoomBounds(deviceRange: ClosedRange<CGFloat>, multiplier: CGFloat) -> ClosedRange<CGFloat> {
        let maximum = min(deviceRange.upperBound, maximumZoom / multiplier)
        return deviceRange.lowerBound...max(deviceRange.lowerBound, maximum)
    }

    static func zoomOptions(in bounds: ClosedRange<CGFloat>, multiplier: CGFloat) -> [CGFloat] {
        let minimum = bounds.lowerBound * multiplier - roundingTolerance
        let maximum = bounds.upperBound * multiplier + roundingTolerance
        return zoomSteps.filter { $0 >= minimum && $0 <= maximum }
    }
}
