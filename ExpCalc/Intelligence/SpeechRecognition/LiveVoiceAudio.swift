@preconcurrency import AVFoundation
import Foundation
import os

/// A single microphone tap feeds the recognizer and the playable fallback recording.
@MainActor
final class LiveVoiceAudio {
    let frames: AsyncStream<[Float]>
    let levels: AsyncStream<Float>
    private let engine = AVAudioEngine()
    private let url: URL
    private var sink: Sink?

    init() throws {
        let session = AVAudioSession.sharedInstance()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("m4a")
        self.url = url
        let stream = AsyncStream<[Float]>.makeStream()
        let meter = AsyncStream<Float>.makeStream(bufferingPolicy: .bufferingNewest(1))
        frames = stream.stream
        levels = meter.stream

        do {
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true)
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                throw CocoaError(.fileWriteUnknown)
            }
            let sink = try Sink(url: url, format: format, samples: stream.continuation, levels: meter.continuation)
            self.sink = sink
            input.installTap(onBus: 0, bufferSize: 4096, format: format) { @Sendable buffer, _ in
                sink.write(buffer)
            }
            try engine.start()
        } catch {
            cancel()
            throw error
        }
    }

    func finish() throws -> Data {
        let fileError = stop()
        defer { try? FileManager.default.removeItem(at: url) }
        if let fileError { throw fileError }
        let audio = try Data(contentsOf: url)
        guard !audio.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return audio
    }

    func cancel() {
        _ = stop()
        try? FileManager.default.removeItem(at: url)
    }

    private func stop() -> (any Error)? {
        guard let sink else {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            return nil
        }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.sink = nil
        let error = sink.finish()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        return error
    }

    // The tap and stop can arrive on different threads. Closing the file under the lock flushes AAC.
    private final class Sink: Sendable {
        private struct State {
            var file: AVAudioFile?
            let converter: AVAudioConverter
            let output: AVAudioFormat
            var fileError: (any Error)?
        }

        private let state: OSAllocatedUnfairLock<State>
        private let samples: AsyncStream<[Float]>.Continuation
        private let levels: AsyncStream<Float>.Continuation

        init(
            url: URL, format: AVAudioFormat,
            samples: AsyncStream<[Float]>.Continuation, levels: AsyncStream<Float>.Continuation
        ) throws {
            guard let output = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false
            ), let converter = AVAudioConverter(from: format, to: output) else {
                throw CocoaError(.fileWriteUnknown)
            }
            // Leave audio context intact at block boundaries for the streaming recognizer.
            converter.primeMethod = .none
            let file = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: Int(format.channelCount),
                AVEncoderBitRateKey: 96_000
            ], commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            self.state = .init(uncheckedState: State(file: file, converter: converter, output: output))
            self.samples = samples
            self.levels = levels
        }

        func write(_ input: AVAudioPCMBuffer) {
            state.withLockUnchecked { state in
                guard let file = state.file else { return }
                if state.fileError == nil {
                    do { try file.write(from: input) }
                    catch { state.fileError = error }
                }
                let count = ceil(Double(input.frameLength) * state.output.sampleRate / input.format.sampleRate)
                guard let buffer = AVAudioPCMBuffer(pcmFormat: state.output, frameCapacity: AVAudioFrameCount(count + 32))
                else { return }
                var supplied = false
                let status = state.converter.convert(to: buffer, error: nil) { _, status in
                    guard !supplied else {
                        status.pointee = .noDataNow
                        return nil
                    }
                    supplied = true
                    status.pointee = .haveData
                    return input
                }
                guard status != .error, let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
                let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
                let power = samples.reduce(Float.zero) { $0 + $1 * $1 } / Float(samples.count)
                let level = max(0.07, min(1, (10 * log10(max(power, 0.000_001)) + 54) / 54))
                self.samples.yield(samples)
                levels.yield(level)
            }
        }

        func finish() -> (any Error)? {
            state.withLockUnchecked { state in
                state.file = nil
                samples.finish()
                levels.finish()
                return state.fileError
            }
        }
    }
}
