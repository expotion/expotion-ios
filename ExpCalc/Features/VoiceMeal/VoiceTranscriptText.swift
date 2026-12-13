import ExpotionDesign
import SwiftUI

struct VoiceTranscriptText: View {
    let text: String
    let committed: String
    let isDictating: Bool
    let maxHeight: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    @State private var stableText = ""
    @State private var words: [TranscriptWord] = []
    @State private var deadline = Date.distantPast
    @State private var animating = false

    private var accent: Color {
        scheme == .dark ? ExpCalcStyle.green : Color(red: 0.04, green: 0.47, blue: 0.24)
    }

    private var snapshot: Snapshot {
        Snapshot(text: text, committed: committed, isDictating: isDictating, reduceMotion: reduceMotion)
    }

    private var label: Text {
        let stable = Text(verbatim: stableText).foregroundColor(.primary.opacity(0.85))
        return words.reduce(stable) { result, word in
            let pending = Text(verbatim: word.text).foregroundColor(accent).customAttribute(word)
            return Text("\(result)\(pending)")
        }
    }

    var body: some View {
        let line = UIFont.systemFont(ofSize: ExpTextStyle.body.size(at: typeSize)).lineHeight
        let height = min(maxHeight, ceil(3.5 * line))
        let content = label
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !animating || reduceMotion)) { context in
            let rendered = content
                .textRenderer(TranscriptRenderer(
                    now: animating ? context.date : .now, reduceMotion: reduceMotion
                ))
                .expFont(.body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(text)
            ViewThatFits(in: .vertical) {
                rendered
                if isDictating {
                    // Grow up from the newest baseline, including when a partial shrinks.
                    rendered
                        .frame(height: height, alignment: .bottom)
                        .mask(alignment: .top) {
                            VStack(spacing: 0) {
                                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                                    .frame(height: line * 0.6)
                                Color.black
                            }
                        }
                } else {
                    ScrollView { rendered }
                        .defaultScrollAnchor(.bottom)
                }
            }
            .frame(maxHeight: height)
            .fixedSize(horizontal: false, vertical: true)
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
        let tail = transcript.changing
        // TinyASR may promote several words to committed in one update. Match
        // the remaining words by position in the full utterance, not in the tail.
        let previous = Dictionary(uniqueKeysWithValues: words.map { ($0.offset, $0) })
        let parts = tail.split(whereSeparator: \.isWhitespace)
        var offset = transcript.stable.count
        var arriving = 0
        var next: [TranscriptWord] = []
        for (index, part) in parts.enumerated() {
            let end = index + 1 < parts.count ? parts[index + 1].startIndex : tail.endIndex
            let segment = String(tail[part.startIndex..<end])
            let old = previous[offset]
            let birth: Date
            if value.reduceMotion {
                birth = .distantPast
            } else if let old, old.token == part {
                birth = old.birth
            } else {
                let step = min(0.06, 0.75 / Double(parts.count))
                birth = now.addingTimeInterval(Double(arriving) * step)
                arriving += 1
            }
            next.append(TranscriptWord(offset: offset, text: segment, birth: birth))
            offset += segment.count
        }
        stableText = String(transcript.stable)
        words = next
        deadline = next.map(\.animationEnd).max() ?? .distantPast
        animating = deadline > now
    }

    nonisolated static func split(_ text: String, committed: String, isDictating: Bool) -> (stable: Substring, changing: Substring) {
        guard isDictating else { return (text[...], "") }
        let count = text.hasPrefix(committed) ? committed.count : 0
        let confirmed = text.index(text.startIndex, offsetBy: count)
        // The recognizer can withhold an entire sentence. Only soften its newest words.
        var start = text.endIndex
        var inWord = false
        var wordCount = 0
        for index in text[confirmed...].indices.reversed() {
            if text[index].isWhitespace {
                inWord = false
            } else {
                if !inWord {
                    guard wordCount < 3 else { break }
                    wordCount += 1
                    inWord = true
                }
                start = index
            }
        }
        return (text[..<start], text[start...])
    }
}

private struct TranscriptWord: TextAttribute {
    static let focus = 0.32
    let offset: Int
    let text: String
    let birth: Date

    var token: Substring { text.prefix { !$0.isWhitespace } }
    var animationEnd: Date { birth.addingTimeInterval(Self.focus) }
}

private struct TranscriptRenderer: TextRenderer {
    let now: Date
    let reduceMotion: Bool

    var displayPadding: EdgeInsets { EdgeInsets(top: 6, leading: 6, bottom: 8, trailing: 6) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                guard !reduceMotion, let word = run[TranscriptWord.self] else {
                    context.draw(run)
                    continue
                }
                let age = now.timeIntervalSince(word.birth)
                guard age > 0 else { continue }
                let remaining = max(0, 1 - age / TranscriptWord.focus)
                var ink = context
                ink.opacity *= 0.82 * min(1, age / 0.1)
                // Never sharpen a guess completely. Only committed text is crisp.
                ink.addFilter(.blur(radius: 0.9 + 2.6 * remaining * remaining))
                if remaining == 0 {
                    ink.draw(run)
                    continue
                }
                // One blur pass for the whole run. Keep glyph advances intact so
                // the animation can't move the line break or adjacent words.
                ink.drawLayer { layer in
                    for (i, glyph) in run.enumerated() {
                        let phase = Double(i) / Double(max(1, run.count - 1))
                        let drift = max(0, 1 - age / (0.18 + 0.14 * phase))
                        let seed = Double(word.offset + i) * 2.4
                        var letter = layer
                        letter.translateBy(x: 6 * cos(seed) * drift, y: (3 + 5 * sin(seed)) * drift)
                        letter.draw(glyph)
                    }
                }
            }
        }
    }
}
