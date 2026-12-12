import ExpotionDesign
import SwiftUI

struct VoiceTranscriptText: View {
    let text: String
    let committed: String
    let isDictating: Bool
    let maxHeight: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var stableText = ""
    @State private var changingWord: TranscriptWord?
    @State private var deadline = Date.distantPast
    @State private var animating = false

    private var accent: Color {
        scheme == .dark ? ExpCalcStyle.green : Color(red: 0.04, green: 0.47, blue: 0.24)
    }

    private var snapshot: Snapshot {
        Snapshot(text: text, committed: committed, isDictating: isDictating, reduceMotion: reduceMotion)
    }

    var body: some View {
        let stable = Text(verbatim: stableText).foregroundColor(.secondary)
        let changing = changingWord.map { word in
            Text(verbatim: word.text).foregroundColor(accent).customAttribute(word)
        } ?? Text(verbatim: "")
        let label = Text("\(stable)\(changing)")
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !animating || reduceMotion)) { context in
            let rendered = label
                .textRenderer(TranscriptRenderer(
                    now: animating ? context.date : .now, reduceMotion: reduceMotion
                ))
                .expFont(.body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(text)
            ViewThatFits(in: .vertical) {
                rendered.fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    rendered
                }
                .defaultScrollAnchor(.bottom)
            }
            .frame(maxHeight: maxHeight)
        }
        .onChange(of: snapshot, initial: true) { _, value in
            updateText(value, now: .now)
        }
        .task(id: deadline) {
            let delay = deadline.timeIntervalSinceNow
            guard delay > 0 else {
                animating = false
                return
            }
            do { try await Task.sleep(for: .seconds(delay)) }
            catch { return }
            animating = false
        }
    }

    private struct Snapshot: Equatable {
        let text: String
        let committed: String
        let isDictating: Bool
        let reduceMotion: Bool
    }

    private func updateText(_ value: Snapshot, now: Date) {
        let transcript = Self.split(value.text, committed: value.committed, isDictating: value.isDictating)
        let changing = String(transcript.changing)
        if changing.isEmpty {
            changingWord = nil
        } else if changingWord?.text != changing || stableText.count != transcript.stable.count {
            changingWord = TranscriptWord(text: changing, birth: now)
        }
        stableText = String(transcript.stable)
        deadline = value.reduceMotion ? .distantPast : changingWord?.animationEnd ?? .distantPast
        animating = deadline > now
    }

    nonisolated static func split(_ text: String, committed: String, isDictating: Bool) -> (stable: Substring, changing: Substring) {
        guard isDictating else { return (text[...], "") }
        let confirmedLength = text.hasPrefix(committed) ? committed.count : 0
        let confirmedEnd = text.index(text.startIndex, offsetBy: confirmedLength)
        let lastSpace = text[confirmedEnd...].lastIndex(where: \.isWhitespace)
        let changingStart = lastSpace.map { text.index(after: $0) } ?? confirmedEnd
        return (text[..<changingStart], text[changingStart...])
    }
}

private struct TranscriptWord: TextAttribute {
    static let entrance = 0.29

    let text: String
    let birth: Date

    var animationEnd: Date {
        birth.addingTimeInterval(Self.entrance)
    }
}

private struct TranscriptRenderer: TextRenderer {
    let now: Date
    let reduceMotion: Bool

    var displayPadding: EdgeInsets { EdgeInsets(top: 3, leading: 3, bottom: 7, trailing: 6) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                guard let word = run[TranscriptWord.self] else {
                    context.draw(run)
                    continue
                }
                let elapsed = now.timeIntervalSince(word.birth)
                let arrival = reduceMotion ? 1 : easeOut(elapsed / TranscriptWord.entrance)
                var ink = context
                if arrival < 1 {
                    ink.translateBy(x: 5 * (1 - arrival), y: 6 * (1 - arrival))
                    ink.opacity *= 0.24 + 0.76 * arrival
                    ink.addFilter(.blur(radius: 3.2 * (1 - arrival)))
                }
                ink.draw(run)
            }
        }
    }

    private func progress(_ value: Double) -> Double {
        min(1, max(0, value))
    }

    private func easeOut(_ value: Double) -> Double {
        let remaining = 1 - progress(value)
        return 1 - remaining * remaining * remaining
    }
}
