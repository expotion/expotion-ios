import AudioToolbox
import AVFoundation

/// A seekable M4A container backed solely by RAM. Access is serialized by the microphone sink.
final class MemoryVoiceRecording {
    private let storage = NSMutableData()
    private var file: AudioFileID?
    private var encoder: ExtAudioFileRef?
    private var hasFrames = false

    init(format: AVAudioFormat) throws {
        guard let output = AVAudioFormat(settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: Int(format.channelCount),
            AVEncoderBitRateKey: 96_000
        ]) else { throw CocoaError(.fileWriteUnknown) }

        // Keep the backing buffer alive through both AAC flush and container finalization.
        let context = Unmanaged.passUnretained(storage).toOpaque()
        try check(AudioFileInitializeWithCallbacks(context, { context, position, count, buffer, actual in
            let bytes = Unmanaged<NSMutableData>.fromOpaque(context).takeUnretainedValue()
            guard position >= 0 else { return kAudio_ParamError }
            let length = min(Int(count), max(0, bytes.length - Int(position)))
            if length > 0 {
                bytes.getBytes(buffer, range: NSRange(location: Int(position), length: length))
            }
            actual.pointee = UInt32(length)
            return noErr
        }, { context, position, count, buffer, actual in
            let bytes = Unmanaged<NSMutableData>.fromOpaque(context).takeUnretainedValue()
            guard position >= 0, position <= 15 * 1024 * 1024 - Int64(count) else { return kAudio_ParamError }
            let end = Int(position) + Int(count)
            if end > bytes.length { bytes.length = end }
            bytes.replaceBytes(in: NSRange(location: Int(position), length: Int(count)), withBytes: buffer)
            actual.pointee = count
            return noErr
        }, { context in
            Int64(Unmanaged<NSMutableData>.fromOpaque(context).takeUnretainedValue().length)
        }, { context, length in
            guard (0...15 * 1024 * 1024).contains(length) else { return kAudio_ParamError }
            Unmanaged<NSMutableData>.fromOpaque(context).takeUnretainedValue().length = Int(length)
            return noErr
        }, kAudioFileM4AType, output.streamDescription, [], &file))
        guard let file else { throw CocoaError(.fileWriteUnknown) }
        try check(ExtAudioFileWrapAudioFileID(file, true, &encoder))
        guard let encoder else { throw CocoaError(.fileWriteUnknown) }
        try check(ExtAudioFileSetProperty(encoder, kExtAudioFileProperty_ClientDataFormat,
                                          UInt32(MemoryLayout<AudioStreamBasicDescription>.size), format.streamDescription))
    }

    func write(from buffer: AVAudioPCMBuffer) throws {
        guard let encoder else { throw CocoaError(.fileWriteUnknown) }
        guard buffer.frameLength > 0 else { return }
        try check(ExtAudioFileWrite(encoder, buffer.frameLength, buffer.audioBufferList))
        hasFrames = true
    }

    func finish() throws -> Data {
        guard encoder != nil, hasFrames else { throw CocoaError(.fileReadCorruptFile) }
        try check(close())
        return Data(referencing: storage)
    }

    private func check(_ status: OSStatus) throws {
        if status != noErr { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    private func close() -> OSStatus {
        let flush = encoder.map(ExtAudioFileDispose) ?? noErr
        encoder = nil
        let finalize = file.map(AudioFileClose) ?? noErr
        file = nil
        return flush == noErr ? finalize : flush
    }

    deinit { _ = close() }
}
