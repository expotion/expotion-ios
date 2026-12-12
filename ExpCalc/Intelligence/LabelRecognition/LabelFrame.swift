import Foundation
import ImageIO

nonisolated struct LabelFrame {
    let orientation: CGImagePropertyOrientation
    let crop: CGRect

    // Match the visible portion of the aspect-fill preview in Vision coordinates.
    init(preview: CGSize, sensor: CGSize, rotation: CGFloat) {
        let angle = (Int(rotation) + 360) % 360
        orientation = switch angle {
        case 90: .right
        case 180: .down
        case 270: .left
        default: .up
        }
        let ratio = angle == 90 || angle == 270 ? sensor.height / sensor.width : sensor.width / sensor.height
        let aspect = preview.width / preview.height
        let width = min(1, aspect / ratio)
        let height = min(1, ratio / aspect)
        crop = CGRect(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height)
    }
}
