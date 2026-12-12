@preconcurrency import AVFoundation
import Vision

/// Vision reads only the visible area. The serial delegate queue drops late frames
/// without blocking the metadata queue, tap-to-focus or the preview.
final class LabelReader: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "ru.exp-calc.label", qos: .userInitiated, autoreleaseFrequency: .workItem)
    // All mutable state belongs to the video delegate queue.
    private var onLines: (@Sendable ([String]) -> Void)?
    private var paused = false
    private var angle: CGFloat = 90
    private var size = CGSize.zero
    private var nextRead = ContinuousClock.now
    private var nextClassification = ContinuousClock.now

    func attach(to session: AVCaptureSession, onLines: @escaping @Sendable ([String]) -> Void) {
        let output = AVCaptureVideoDataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.alwaysDiscardsLateVideoFrames = true
        // Leave pixels in sensor orientation; Vision applies the preview rotation.
        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(0) {
            connection.videoRotationAngle = 0
        }
        queue.async { self.onLines = onLines }
        output.setSampleBufferDelegate(self, queue: queue)
    }

    func setPreview(angle: CGFloat, size: CGSize) {
        queue.async {
            self.angle = angle
            self.size = size
        }
    }

    func setPaused(_ value: Bool) {
        queue.async { self.paused = value }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ContinuousClock.now
        guard !paused, now >= nextRead, size.width > 0, size.height > 0,
              let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        nextRead = now.advanced(by: .milliseconds(400))
        let rotation = (Int(angle - connection.videoRotationAngle) + 360) % 360
        let orientation: CGImagePropertyOrientation = switch rotation {
        case 90: .right
        case 180: .down
        case 270: .left
        default: .up
        }
        let width = CGFloat(CVPixelBufferGetWidth(pixels))
        let height = CGFloat(CVPixelBufferGetHeight(pixels))
        let ratio = rotation == 90 || rotation == 270 ? height / width : width / height
        let aspect = size.width / size.height
        let w = min(1, aspect / ratio)
        let h = min(1, ratio / aspect)
        let crop = CGRect(x: (1 - w) / 2, y: (1 - h) / 2, width: w, height: h)
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientation)
        let request = VNRecognizeTextRequest()
        request.regionOfInterest = crop
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ru-RU", "en-US"]
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.012
        do {
            try handler.perform([request])
            let lines = Self.rows(request.results ?? [])
            if !lines.isEmpty {
                onLines?(lines)
                return
            }
            guard now >= nextClassification else { return }
            nextClassification = now.advanced(by: .seconds(2))
            let classifier = VNClassifyImageRequest()
            classifier.regionOfInterest = crop
            try handler.perform([classifier])
            for match in classifier.results ?? [] where match.confidence >= 0.35 {
                if let name = MealPhotoLabels.foodNames[match.identifier.lowercased()] {
                    onLines?([name])
                    return
                }
            }
            onLines?([])
        } catch {
            onLines?([])
        }
    }

    private static func rows(_ observations: [VNRecognizedTextObservation]) -> [String] {
        // Tables often arrive as separate name, value and unit observations.
        var rows: [[(box: CGRect, text: String)]] = []
        for item in observations.sorted(by: { $0.boundingBox.midY > $1.boundingBox.midY }) {
            guard let match = item.topCandidates(1).first else { continue }
            let text = match.string.trimmingCharacters(in: .whitespacesAndNewlines)
            // Vision can assign only 0.3 to a perfectly legible short cell like “5 г”.
            // The live readout separately requires two matching nutrition readings.
            let minimum: Float = text.contains(where: \.isNumber) ? 0.2 : 0.4
            guard !text.isEmpty, match.confidence >= minimum else { continue }
            let box = item.boundingBox
            if let first = rows.last?.first?.box,
               abs(first.midY - box.midY) <= min(first.height, box.height) * 0.55 {
                rows[rows.count - 1].append((box, text))
            } else {
                rows.append([(box, text)])
            }
        }
        return rows.map { row in
            row.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ")
        }
    }
}
