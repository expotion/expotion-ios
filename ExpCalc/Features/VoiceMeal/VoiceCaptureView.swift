import ExpotionDesign
@preconcurrency import AVFoundation
import SwiftUI

struct VoiceCaptureView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var model: VoiceCaptureModel

    let meter: VoiceLightMeter

    init(meter: VoiceLightMeter, onTranscript: @escaping @MainActor (String, String, Bool) -> Void,
         onRecording: @escaping @MainActor (Data?) async throws -> Void) {
        self.meter = meter
        _model = State(initialValue: VoiceCaptureModel(onTranscript: onTranscript, onRecording: onRecording))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let errorMessage = model.errorMessage {
                Label(errorMessage, fixedSymbol: "exclamationmark.circle", size: 15)
                    .expFont(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if model.needsSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                Button(L("Открыть настройки")) { openURL(url) }
                    .buttonStyle(.glass)
                    .tint(.primary)
            }
            recorderBar
        }
        .onAppear { model.appear(isBackground: scenePhase == .background) }
        .onDisappear { model.disappear() }
        .onChange(of: scenePhase) { _, phase in model.setBackground(phase == .background) }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notification in
            guard let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: type) == .began else { return }
            model.interruptRecording()
        }
        .task {
            try? await TinyASRSession.warmUp()
        }
        .task(id: model.recordingID) { await model.sampleLevels(meter: meter) }
        .task(id: model.startedAt) { await model.enforceTimeLimit() }
    }

    private var recorderBar: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if model.upload != nil || model.isFinishing {
                    capsule {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel(L("Выделяем продукты"))
                    }
                } else if let startedAt = model.startedAt {
                    roundButton(L("Удалить запись"), icon: "trash", action: model.discardRecording)
                    capsule {
                        TimelineView(.periodic(from: startedAt, by: 1)) { context in
                            HStack(spacing: 9) {
                                Circle().fill(.red).frame(width: 7, height: 7)
                                duration(context.date.timeIntervalSince(startedAt))
                                VoiceWaveform(levels: Array(model.samples.suffix(VoicePolicy.waveformBars)), tint: ExpCalcStyle.green)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel(L("Идёт запись"))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    roundButton(L("Остановить запись"), icon: "stop.fill", tint: .red, action: model.finishRecording)
                } else if model.hasPendingRecording {
                    roundButton(L("Удалить запись"), icon: "trash", action: model.discardRecording)
                    if model.pendingAudio != nil {
                        capsule {
                            Button(action: model.togglePlayback) {
                                HStack(spacing: 8) {
                                    Image(systemName: model.playback == nil ? "play.fill" : "pause.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                    VoiceWaveform(levels: previewSamples, tint: ExpCalcStyle.green)
                                    duration(model.recordedDuration)
                                }
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .contentShape(Rectangle())
                            }
                            .foregroundStyle(.primary)
                            .buttonStyle(.plain)
                            .accessibilityLabel(model.playback == nil ? L("Прослушать запись") : L("Приостановить воспроизведение"))
                        }
                    } else {
                        Spacer(minLength: 0)
                    }
                    roundButton(L("Повторить разбор"), icon: "arrow.clockwise", tint: ExpCalcStyle.green, action: model.sendRecording)
                } else {
                    capsule {
                        Button(action: model.requestRecording) {
                            Text(model.isRequestingPermission ? L("Подключаем микрофон…") : L("Назови продукты и количество"))
                                .expFont(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isRequestingPermission)
                    }
                    roundButton(L("Начать запись"), icon: "mic.fill", tint: ExpCalcStyle.green, action: model.requestRecording)
                        .onLongPressGesture(minimumDuration: 0.18, maximumDistance: 38) {
                            model.requestRecording()
                        }
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 10).onChanged { value in
                                guard value.translation.height < -24, !model.didSwipeToRecord else { return }
                                model.didSwipeToRecord = true
                                model.requestRecording()
                            }
                            .onEnded { _ in model.didSwipeToRecord = false }
                        )
                        .disabled(model.isRequestingPermission)
                }
            }
        }
    }

    private var previewSamples: [CGFloat] {
        guard model.samples.count > VoicePolicy.waveformBars else { return model.samples }
        return (0..<VoicePolicy.waveformBars).map { index in
            let lower = index * model.samples.count / VoicePolicy.waveformBars
            let upper = (index + 1) * model.samples.count / VoicePolicy.waveformBars
            return model.samples[lower..<upper].max() ?? 0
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

}

private struct VoiceWaveform: View {
    let levels: [CGFloat]
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let stride: CGFloat = 4
            let count = min(VoicePolicy.waveformBars, Int(size.width / stride))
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
