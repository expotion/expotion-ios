@preconcurrency import AVFoundation
import Foundation
import Observation

@MainActor @Observable
final class VoiceCaptureModel {
    private let onLevel: @MainActor (Float?) -> Void
    private let onTranscript: @MainActor (String, String, Bool) -> Void
    private let onRecording: @MainActor (Data?) async throws -> Void
    private var isBackground = false

    init(onLevel: @escaping @MainActor (Float?) -> Void,
         onTranscript: @escaping @MainActor (String, String, Bool) -> Void,
         onRecording: @escaping @MainActor (Data?) async throws -> Void) {
        self.onLevel = onLevel
        self.onTranscript = onTranscript
        self.onRecording = onRecording
    }

    private(set) var audio: LiveVoiceAudio?
    private(set) var startedAt: Date?
    private(set) var pendingAudio: Data?
    private(set) var hasPendingRecording = false
    private var didAutoStart = false
    private(set) var samples: [CGFloat] = []
    private(set) var recordedDuration: TimeInterval = 0
    private var player: AVAudioPlayer?
    private(set) var playback: Task<Void, Never>?
    private var recognition: Task<Void, Never>?
    private(set) var upload: Task<Void, Never>?
    private(set) var isFinishing = false
    private(set) var isRequestingPermission = false
    private var isVisible = false
    private(set) var errorMessage: String?
    private(set) var needsSettings = false
    private(set) var recordingID: UUID?
    var didSwipeToRecord = false

    func appear(isBackground: Bool) {
        self.isBackground = isBackground
        isVisible = true
        guard !didAutoStart else { return }
        didAutoStart = true
        requestRecording()
    }

    func disappear() {
        isVisible = false
        cancelRecording()
        stopPlayback()
        upload?.cancel()
    }

    func setBackground(_ background: Bool) {
        isBackground = background
        guard background else { return }
        stopPlayback()
        interruptRecording()
    }

    func sampleLevels() async {
        guard let audio, let id = recordingID else { return }
        for await level in audio.levels {
            guard !Task.isCancelled, recordingID == id, self.audio != nil else { return }
            onLevel(level)
            samples.append(CGFloat(level))
        }
    }

    func enforceTimeLimit() async {
        guard let startedAt, let id = recordingID else { return }
        let remaining = VoicePolicy.maximumRecordingDuration - Date().timeIntervalSince(startedAt)
        do { try await Task.sleep(for: .seconds(max(0, remaining))) }
        catch { return }
        guard !Task.isCancelled, recordingID == id, self.audio != nil else { return }
        finishRecording()
    }

    func requestRecording() {
        guard !isRequestingPermission, audio == nil else { return }
        errorMessage = nil
        needsSettings = false
        isRequestingPermission = true
        Task { @MainActor in
            defer { isRequestingPermission = false }
            let allowed = await AVAudioApplication.requestRecordPermission()
            guard isVisible, !isBackground else { return }
            guard allowed else {
                errorMessage = "Разрешите доступ к микрофону."
                needsSettings = true
                return
            }
            startRecording()
        }
    }

    private func startRecording() {
        stopPlayback()
        do {
            let capture = try LiveVoiceAudio()
            let id = UUID()
            recordingID = id
            pendingAudio = nil
            hasPendingRecording = false
            samples = []
            audio = capture
            startedAt = Date()
            onTranscript("", "", false)

            recognition = Task { @MainActor in
                await LiveSpeechRecognition.transcribe(capture.frames) { [weak self] text, stable, final in
                    guard let self, self.recordingID == id else { return }
                    self.onTranscript(text, stable, final)
                }
            }
        } catch {
            errorMessage = "Не удалось начать запись. Проверьте микрофон и попробуйте снова."
        }
    }

    func finishRecording() {
        guard let audio, let startedAt, let id = recordingID else { return }
        onLevel(nil)
        self.audio = nil
        self.startedAt = nil
        let duration = Date().timeIntervalSince(startedAt)
        guard duration >= VoicePolicy.minimumRecordingDuration else {
            cancelRecording()
            audio.cancel()
            onTranscript("", "", true)
            errorMessage = "Запись слишком короткая. Назовите продукты и попробуйте ещё раз."
            return
        }
        isFinishing = true
        let savedAudio = try? audio.finish()
        let recognition = self.recognition
        Task { @MainActor in
            await recognition?.value
            guard recordingID == id else { return }
            self.recognition = nil
            recordedDuration = duration
            pendingAudio = savedAudio
            hasPendingRecording = true
            isFinishing = false
            sendRecording()
        }
    }

    func sendRecording() {
        stopPlayback()
        guard hasPendingRecording, upload == nil else { return }
        let recordingData = pendingAudio
        errorMessage = nil
        upload = Task { @MainActor in
            defer { upload = nil }
            do {
                try await onRecording(recordingData)
                try Task.checkCancellation()
                self.pendingAudio = nil
                hasPendingRecording = false
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = ConnectionRegion.inlineMessage(for: error)
            }
        }
    }

    func interruptRecording() {
        guard audio != nil else { return }
        discardRecording()
        errorMessage = "Запись прервана. Начните её заново."
    }

    private func cancelRecording() {
        onLevel(nil)
        recordingID = nil
        recognition?.cancel()
        recognition = nil
        audio?.cancel()
        audio = nil
        startedAt = nil
        didSwipeToRecord = false
        isFinishing = false
    }

    func discardRecording() {
        stopPlayback()
        cancelRecording()
        pendingAudio = nil
        hasPendingRecording = false
        recordedDuration = 0
        samples = []
        errorMessage = nil
        onTranscript("", "", true)
    }

    func togglePlayback() {
        if let player, player.isPlaying {
            playback?.cancel()
            playback = nil
            player.pause()
            return
        }
        guard let pendingAudio else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback)
            try session.setActive(true)
            let recording = try player ?? AVAudioPlayer(data: pendingAudio)
            guard recording.play() else { throw CocoaError(.fileReadUnknown) }
            player = recording
            playback = Task { @MainActor in
                do { try await Task.sleep(for: .seconds(recording.duration - recording.currentTime)) }
                catch { return }
                stopPlayback()
            }
        } catch {
            stopPlayback()
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            errorMessage = "Не удалось воспроизвести запись."
        }
    }

    private func stopPlayback() {
        guard let player else { return }
        playback?.cancel()
        playback = nil
        player.stop()
        self.player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
