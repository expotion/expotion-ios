import ExpotionDesign
@preconcurrency import AVFoundation
import SwiftUI

struct VoiceCaptureView<Content: View>: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var model: VoiceCaptureModel

    let meter: VoiceLightMeter
    private let content: (VoiceCaptureNotice?) -> Content
    private var visibleRecordingStart: Date? { scenePhase == .active ? model.startedAt : nil }

    init(meter: VoiceLightMeter, onTranscript: @escaping @MainActor (String, String, Bool) -> Void,
         onRecording: @escaping @MainActor (Data?) async throws -> Void,
         @ViewBuilder content: @escaping (VoiceCaptureNotice?) -> Content) {
        self.meter = meter
        self.content = content
        _model = State(initialValue: VoiceCaptureModel(onTranscript: onTranscript, onRecording: onRecording))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            content(model.errorMessage.map { VoiceCaptureNotice(message: $0, needsSettings: model.needsSettings) })
            recorderBar
        }
        .accessibilityAction(.magicTap) {
            if model.startedAt != nil {
                model.finishRecording()
            } else if model.upload == nil, model.pendingAudio != nil {
                model.togglePlayback()
            }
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
        .task(id: visibleRecordingStart) { [start = visibleRecordingStart] in
            await VoiceCaptureIdleTimer.shared.keepAwake(since: start)
        }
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
                                if !typeSize.isAccessibilitySize {
                                    VoiceWaveform(levels: Array(model.samples.suffix(VoicePolicy.waveformBars)), tint: ExpCalcStyle.green)
                                }
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(L("Идёт запись"))
                            .accessibilityValue(durationText(context.date.timeIntervalSince(startedAt)))
                            .accessibilityAddTraits(.updatesFrequently)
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
                                    if !typeSize.isAccessibilitySize {
                                        VoiceWaveform(levels: previewSamples, tint: ExpCalcStyle.green)
                                    }
                                    duration(model.recordedDuration)
                                }
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .contentShape(Rectangle())
                            }
                            .foregroundStyle(.primary)
                            .buttonStyle(.plain)
                            .accessibilityLabel(model.playback == nil ? L("Прослушать запись") : L("Приостановить воспроизведение"))
                            .accessibilityValue(durationText(model.recordedDuration))
                        }
                    } else {
                        Spacer(minLength: 0)
                    }
                    roundButton(L("Повторить разбор"), icon: "arrow.clockwise", tint: ExpCalcStyle.green, action: model.sendRecording)
                } else {
                    capsule {
                        Button(action: model.requestRecording) {
                            Text(recordPrompt)
                                .expFont(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isRequestingPermission)
                        .accessibilityHidden(!model.isRequestingPermission)
                    }
                    roundButton(L("Начать запись"), icon: "mic.fill", tint: ExpCalcStyle.green, action: model.requestRecording)
                        .accessibilityHint(L("Назови продукты и количество"))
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

    private var recordPrompt: String {
        if model.isRequestingPermission { return L("Подключаем микрофон…") }
        return typeSize.isAccessibilitySize ? L("Начать запись") : L("Назови продукты и количество")
    }

    private func durationText(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(0, Int(seconds))).formatted(.time(pattern: .minuteSecond))
    }

    private func duration(_ seconds: TimeInterval) -> some View {
        Text(durationText(seconds))
            .expFont(.footnote, weight: .medium)
            .monospacedDigit()
            .fixedSize()
    }

    private func capsule(@ViewBuilder content: () -> some View) -> some View {
        content()
            .padding(.horizontal, 13)
            .frame(minHeight: 48)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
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

struct VoiceCaptureNotice: View {
    let message: String
    let needsSettings: Bool
    @Environment(\.openURL) private var openURL
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(message, fixedSymbol: "exclamationmark.circle", size: 15)
                .expFont(.footnote)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityFocused($focused)
                .onChange(of: message, initial: true) { _, _ in focused = true }
            if needsSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                Button { openURL(url) } label: {
                    Text(L("Открыть настройки"))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.glass)
                .tint(.primary)
            }
        }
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
