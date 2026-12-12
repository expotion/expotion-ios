@preconcurrency import AVFoundation
import Vision

/// Vision reads only the visible area. The serial delegate queue drops late frames
/// without blocking the metadata queue, tap-to-focus or the preview.
final class LabelReader: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private enum Policy {
        static let readInterval: Duration = .milliseconds(400)
        static let classificationInterval: Duration = .seconds(2)
        static let minimumTextHeight: Float = 0.012
        static let classificationConfidence: Float = 0.35
    }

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
        nextRead = now.advanced(by: Policy.readInterval)
        let frame = LabelFrame(
            preview: size,
            sensor: CGSize(width: CVPixelBufferGetWidth(pixels), height: CVPixelBufferGetHeight(pixels)),
            rotation: angle - connection.videoRotationAngle
        )
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: frame.orientation)
        let request = VNRecognizeTextRequest()
        request.regionOfInterest = frame.crop
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ru-RU", "en-US"]
        request.usesLanguageCorrection = false
        request.minimumTextHeight = Policy.minimumTextHeight
        do {
            try handler.perform([request])
            let lines = Self.rows(request.results ?? [])
            if !lines.isEmpty {
                onLines?(lines)
                return
            }
            guard now >= nextClassification else { return }
            nextClassification = now.advanced(by: Policy.classificationInterval)
            let classifier = VNClassifyImageRequest()
            classifier.regionOfInterest = frame.crop
            try handler.perform([classifier])
            for match in classifier.results ?? [] where match.confidence >= Policy.classificationConfidence {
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
        LabelRows.assemble(observations.compactMap { observation in
            guard let match = observation.topCandidates(1).first else { return nil }
            return LabelRows.Cell(box: observation.boundingBox, text: match.string, confidence: match.confidence)
        })
    }
}
