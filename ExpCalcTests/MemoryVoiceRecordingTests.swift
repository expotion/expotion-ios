import AVFoundation
import Testing
@testable import ExpCalc

struct MemoryVoiceRecordingTests {
    @Test(arguments: [8_000.0, 16_000, 44_100, 48_000])
    func fallbackIsPlayableFromMemory(sampleRate: Double) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096))
        let channel = try #require(buffer.floatChannelData?[0])
        buffer.frameLength = 4096
        for i in 0..<4096 { channel[i] = sin(Float(i) * 0.1) * 0.4 }
        let recording = try MemoryVoiceRecording(format: format)
        for _ in 0..<16 { try recording.write(from: buffer) }
        let audio = try recording.finish()
        #expect(String(decoding: audio.dropFirst(4).prefix(4), as: UTF8.self) == "ftyp")
        let player = try AVAudioPlayer(data: audio)
        #expect(abs(player.duration - 65_536.0 / sampleRate) < 0.05)
        #expect(player.format.streamDescription.pointee.mFormatID == kAudioFormatMPEG4AAC)
        #expect(throws: CocoaError.self) { try recording.finish() }
    }
}
