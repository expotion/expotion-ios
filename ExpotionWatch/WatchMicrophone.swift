import AVFAudio
import Foundation
import os


/// Only the active recording may deliver frames, including after a permission dialog.
@MainActor
final class WatchMicrophone: WatchRecordingSource {
    private var recordingID: UUID?
    private var capture: MicrophoneCapture?

    func start(
        onFrame: @escaping @MainActor @Sendable (Data, Float) -> Void,
        onFailure: @escaping @MainActor @Sendable () -> Void
    ) async throws {
        stop()
        try Task.checkCancellation()
        let id = UUID()
        recordingID = id
        let granted = await AVAudioApplication.requestRecordPermission()
        guard recordingID == id else { throw CancellationError() }
        guard !Task.isCancelled, granted else {
            stop()
            try Task.checkCancellation()
            throw WatchMicrophoneError.denied
        }

        let failed: @Sendable () -> Void = { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.recordingID == id else { return }
                self.stop()
                onFailure()
            }
        }
        do {
            let capture = MicrophoneCapture()
            self.capture = capture
            try capture.begin(onFailure: failed) { [weak self] data, level in
                DispatchQueue.main.async {
                    guard self?.recordingID == id else { return }
                    onFrame(data, level)
                }
            }
            try Task.checkCancellation()
        } catch {
            stop()
            try Task.checkCancellation()
            throw WatchMicrophoneError.unavailable
        }
    }

    func stop() {
        recordingID = nil
        capture = nil
    }
}

/// Scoped to a single start. Releasing it also cleans up partially initialized sessions.
private final class MicrophoneCapture {
    private let session = AVAudioSession.sharedInstance()
    private var engine: AVAudioEngine?
    private var observers: [NSObjectProtocol] = []

    func begin(
        onFailure: @escaping @Sendable () -> Void,
        onFrame: @escaping @Sendable (Data, Float) -> Void
    ) throws {
        try session.setCategory(.record, mode: .measurement)
        try session.setActive(true)
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let encoder = try MicrophonePCM(format: format)
        let size = AVAudioFrameCount((format.sampleRate / 10).rounded(.up))
        let process: @Sendable (AVAudioPCMBuffer) -> Void = { buffer in
            do {
                if let (bytes, level) = try encoder.encode(buffer) {
                    onFrame(bytes, level)
                }
            } catch {
                onFailure()
            }
        }
        #if compiler(>=6.4)
        if #available(watchOS 27, *) {
            try input.installAudioTap(onBus: 0, bufferSize: size, format: format) { buffer, _ in
                process(AVAudioPCMBuffer(copying: buffer))
            }
        } else {
            input.installTap(onBus: 0, bufferSize: size, format: format) { @Sendable buffer, _ in process(buffer) }
        }
        #else
        input.installTap(onBus: 0, bufferSize: size, format: format) { @Sendable buffer, _ in process(buffer) }
        #endif
        self.engine = engine

        var interruptions = [AVAudioSession.mediaServicesWereLostNotification, AVAudioSession.mediaServicesWereResetNotification]
        #if compiler(>=6.4)
        if #available(watchOS 27, *) {
            interruptions.append(AVAudioSession.didBecomeInactiveNotification)
        } else {
            interruptions.append(AVAudioSession.interruptionNotification)
        }
        #else
        interruptions.append(AVAudioSession.interruptionNotification)
        #endif
        let center = NotificationCenter.default
        observers = interruptions.map { name in
            center.addObserver(forName: name, object: nil, queue: nil) { _ in onFailure() }
        }
        observers.append(center.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { _ in onFailure() })
        try engine.start()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// Retain the resampler across taps. Native 16-bit PCM is little-endian on Apple Watch.
private final class MicrophonePCM: Sendable {
    private let converter: OSAllocatedUnfairLock<AVAudioConverter>

    init(format: AVAudioFormat) throws {
        guard format.sampleRate.isFinite, format.sampleRate > 0, format.channelCount > 0,
              let mono = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000,
                                       channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: format, to: mono) else {
            throw WatchMicrophoneError.unavailable
        }
        converter.primeMethod = .none
        self.converter = .init(uncheckedState: converter)
    }

    func encode(_ input: AVAudioPCMBuffer) throws -> (Data, Float)? {
        guard input.frameLength > 0 else { return nil }
        return try converter.withLockUnchecked { converter in
            let format = converter.outputFormat
            let frames = ceil(Double(input.frameLength) * format.sampleRate / converter.inputFormat.sampleRate)
            guard input.format == converter.inputFormat,
                  let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))
            else { throw WatchMicrophoneError.unavailable }
            var supplied = false
            let result = converter.convert(to: output, error: nil) { _, status in
                guard !supplied else {
                    status.pointee = .noDataNow
                    return nil
                }
                supplied = true
                status.pointee = .haveData
                return input
            }
            guard result != .error, let channel = output.int16ChannelData?[0] else {
                throw WatchMicrophoneError.unavailable
            }
            guard output.frameLength > 0 else { return nil }
            let samples = UnsafeBufferPointer(start: channel, count: Int(output.frameLength))
            let power = samples.reduce(Float.zero) { $0 + Float($1) * Float($1) }
                / (Float(samples.count) * 32_768 * 32_768)
            let level = min(1, max(0, (10 * log10(max(power, 0.000_001)) + 54) / 54))
            return (Data(buffer: samples), level)
        }
    }
}
