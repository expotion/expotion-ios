@preconcurrency import AVFoundation
import SwiftUI

struct VoiceCaptureView: View {
    let onTranscript: (String, String, Bool) -> Void
    let onRecording: (Data?) async throws -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var audio: LiveVoiceAudio?
    @State private var startedAt: Date?
    @State private var pendingAudio: Data?
    @State private var hasPendingRecording = false
    @State private var didAutoStart = false
    @State private var samples: [CGFloat] = []
    @State private var recordedDuration: TimeInterval = 0
    @State private var player: AVAudioPlayer?
    @State private var playback: Task<Void, Never>?
    @State private var recognition: Task<Void, Never>?
    @State private var upload: Task<Void, Never>?
    @State private var isFinishing = false
    @State private var isRequestingPermission = false
    @State private var isVisible = false
    @State private var errorMessage: String?
    @State private var needsSettings = false
    @State private var recordingID: UUID?
    @State private var didSwipeToRecord = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let errorMessage {
                Label(errorMessage, fixedSymbol: "exclamationmark.circle", size: 15)
                    .expFont(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if needsSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                Button("Открыть настройки") { openURL(url) }
                    .buttonStyle(.glass)
                    .tint(.primary)
            }
            recorderBar
        }
        .onAppear {
            isVisible = true
            guard !didAutoStart else { return }
            didAutoStart = true
            requestRecording()
        }
        .onDisappear {
            isVisible = false
            cancelRecording()
            stopPlayback()
            upload?.cancel()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .background else { return }
            stopPlayback()
            interruptRecording()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notification in
            guard let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: type) == .began else { return }
            interruptRecording()
        }
        .task {
            try? await TinyASRSession.warmUp()
        }
        .task(id: recordingID) {
            guard let audio, let id = recordingID else { return }
            for await level in audio.levels {
                guard !Task.isCancelled, recordingID == id else { return }
                samples.append(CGFloat(level))
            }
        }
        .task(id: startedAt) {
            guard let startedAt else { return }
            do { try await Task.sleep(until: .now + .seconds(max(0, 119 - Date().timeIntervalSince(startedAt)))) }
            catch { return }
            finishRecording()
        }
    }

    private var recorderBar: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if upload != nil || isFinishing {
                    capsule {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel("Выделяем продукты")
                    }
                } else if let startedAt {
                    roundButton("Удалить запись", icon: "trash", action: discardRecording)
                    capsule {
                        TimelineView(.periodic(from: startedAt, by: 1)) { context in
                            HStack(spacing: 9) {
                                Circle().fill(.red).frame(width: 7, height: 7)
                                duration(context.date.timeIntervalSince(startedAt))
                                VoiceWaveform(levels: Array(samples.suffix(28)), tint: ExpCalcStyle.green)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("Идёт запись")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    roundButton("Остановить запись", icon: "stop.fill", tint: .red, action: finishRecording)
                } else if hasPendingRecording {
                    roundButton("Удалить запись", icon: "trash", action: discardRecording)
                    if pendingAudio != nil {
                        capsule {
                            Button(action: togglePlayback) {
                                HStack(spacing: 8) {
                                    Image(systemName: playback == nil ? "play.fill" : "pause.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                    VoiceWaveform(levels: previewSamples, tint: ExpCalcStyle.green)
                                    duration(recordedDuration)
                                }
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .contentShape(Rectangle())
                            }
                            .foregroundStyle(.primary)
                            .buttonStyle(.plain)
                            .accessibilityLabel(playback == nil ? "Прослушать запись" : "Приостановить воспроизведение")
                        }
                    } else {
                        Spacer(minLength: 0)
                    }
                    roundButton("Повторить разбор", icon: "arrow.clockwise", tint: ExpCalcStyle.green, action: sendRecording)
                } else {
                    capsule {
                        Button(action: requestRecording) {
                            Text(isRequestingPermission ? "Подключаем микрофон…" : "Назови продукты и количество")
                                .expFont(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isRequestingPermission)
                    }
                    roundButton("Начать запись", icon: "mic.fill", tint: ExpCalcStyle.green, action: requestRecording)
                        .onLongPressGesture(minimumDuration: 0.18, maximumDistance: 38) {
                            requestRecording()
                        }
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 10).onChanged { value in
                                guard value.translation.height < -24, !didSwipeToRecord else { return }
                                didSwipeToRecord = true
                                requestRecording()
                            }
                            .onEnded { _ in didSwipeToRecord = false }
                        )
                        .disabled(isRequestingPermission)
                }
            }
        }
    }

    private var previewSamples: [CGFloat] {
        guard samples.count > 28 else { return samples }
        return (0..<28).map { index in
            let lower = index * samples.count / 28
            let upper = (index + 1) * samples.count / 28
            return samples[lower..<upper].max() ?? 0
        }
    }

    private func duration(_ seconds: TimeInterval) -> some View {
        Text(Duration.seconds(max(0, Int(seconds))).formatted(.time(pattern: .minuteSecond)))
            .expFont(.footnote, weight: .medium)
            .monospacedDigit()
            .fixedSize()
    }

    private func capsule(@ViewBuilder content: () -> some View) -> some View {
        content()
            .padding(.horizontal, 13)
            .frame(minHeight: 48)
            .glassEffect(.regular, in: .capsule)
    }

    private func roundButton(
        _ title: String, icon: String, tint: Color? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(tint == nil ? Color.primary : .white)
                .frame(width: 48, height: 48)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(tint.map { .regular.tint($0).interactive() } ?? .regular.interactive(), in: .circle)
        .accessibilityLabel(title)
    }

    private func requestRecording() {
        guard !isRequestingPermission, audio == nil else { return }
        errorMessage = nil
        needsSettings = false
        isRequestingPermission = true
        Task { @MainActor in
            defer { isRequestingPermission = false }
            let allowed = await AVAudioApplication.requestRecordPermission()
            guard isVisible, scenePhase != .background else { return }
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
                // Audio keeps arriving while the model is prepared. The stream retains the start
                // of the utterance and the fallback recording is independent of recognition.
                var recognizer = try? await TinyASRSession.prepare(language: "ru")
                var previousText = ""
                var previousCommitted = ""
                for await samples in capture.frames {
                    guard !Task.isCancelled, recordingID == id else { return }
                    if let current = recognizer {
                        do {
                            let update = try await current.push(samples)
                            guard !Task.isCancelled, recordingID == id else { return }
                            if update.text != previousText || update.committedText != previousCommitted {
                                previousText = update.text
                                previousCommitted = update.committedText
                                onTranscript(update.text, update.committedText, false)
                            }
                        } catch {
                            recognizer = nil
                            onTranscript("", "", false)
                        }
                    }
                }
                guard !Task.isCancelled, recordingID == id else { return }
                if let recognizer, let result = try? await recognizer.finish(),
                   !Task.isCancelled, recordingID == id {
                    onTranscript(result.text, result.text, true)
                } else if !Task.isCancelled, recordingID == id {
                    onTranscript("", "", true)
                }
            }
        } catch {
            errorMessage = "Не удалось начать запись. Проверьте микрофон и попробуйте снова."
        }
    }

    private func finishRecording() {
        guard let audio, let startedAt, let id = recordingID else { return }
        self.audio = nil
        self.startedAt = nil
        let duration = Date().timeIntervalSince(startedAt)
        guard duration >= 0.5 else {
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

    private func sendRecording() {
        stopPlayback()
        guard hasPendingRecording, upload == nil else { return }
        let pendingAudio = pendingAudio
        errorMessage = nil
        upload = Task { @MainActor in
            defer { upload = nil }
            do {
                try await onRecording(pendingAudio)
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

    private func interruptRecording() {
        guard audio != nil else { return }
        discardRecording()
        errorMessage = "Запись прервана. Начните её заново."
    }

    private func cancelRecording() {
        recordingID = nil
        recognition?.cancel()
        recognition = nil
        audio?.cancel()
        audio = nil
        startedAt = nil
        didSwipeToRecord = false
        isFinishing = false
    }

    private func discardRecording() {
        stopPlayback()
        cancelRecording()
        pendingAudio = nil
        hasPendingRecording = false
        recordedDuration = 0
        samples = []
        errorMessage = nil
        onTranscript("", "", true)
    }

    private func togglePlayback() {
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

private struct VoiceWaveform: View {
    let levels: [CGFloat]
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let stride: CGFloat = 4
            let count = min(28, Int(size.width / stride))
            guard count > 0 else { return }
            let visible = levels.suffix(count)
            let baseline = count - visible.count
            for index in 0..<count {
                let level = index < baseline ? 0 : visible[visible.startIndex + index - baseline]
                let height = 3 + (size.height - 3) * level
                let bar = CGRect(
                    x: CGFloat(index) * stride,
                    y: (size.height - height) / 2,
                    width: 2,
                    height: height
                )
                context.fill(Path(roundedRect: bar, cornerRadius: 1), with: .color(tint.opacity(level == 0 ? 0.24 : 0.9)))
            }
        }
        .frame(height: 24)
        .accessibilityHidden(true)
    }
}
