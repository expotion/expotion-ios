import SwiftUI

struct VoiceTranscriptText: View {
    let text: String
    let committed: String
    let isDictating: Bool
    let maxHeight: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var words: [TranscriptWord] = []
    @State private var deadline = Date.distantPast
    @State private var animating = false

    private var accent: Color {
        scheme == .dark ? ExpCalcStyle.green : Color(red: 0.04, green: 0.47, blue: 0.24)
    }

    private var snapshot: Snapshot {
        Snapshot(text: text, committed: committed, isDictating: isDictating, reduceMotion: reduceMotion)
    }

    var body: some View {
        let label = words.reduce(Text(verbatim: "")) { label, word in
            Text("\(label)\(Text(verbatim: word.text).foregroundColor(.white).customAttribute(word))")
        }
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !animating || reduceMotion)) { context in
            let rendered = label
                .textRenderer(TranscriptRenderer(
                    now: animating ? context.date : .now, accent: accent, reduceMotion: reduceMotion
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
            updateWords(value, now: .now)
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

    private func updateWords(_ value: Snapshot, now: Date) {
        let pieces = value.text.ranges(of: /\s*\S+|\s+/).map { String(value.text[$0]) }
        let committedCount = value.text.hasPrefix(value.committed) ? value.committed.count : 0
        let sharedPrefix = zip(words, pieces).prefix(while: { $0.text == $1 }).count
        let sharedSuffix = zip(words.dropFirst(sharedPrefix).reversed(), pieces.dropFirst(sharedPrefix).reversed())
            .prefix(while: { $0.text == $1 }).count

        var offset = 0
        var entering = 0
        words = pieces.enumerated().map { index, piece in
            offset += piece.count
            let provisional = value.isDictating && offset > committedCount
            let previous: TranscriptWord?
            if index < sharedPrefix {
                previous = words[index]
            } else if index >= pieces.count - sharedSuffix {
                previous = words[index + words.count - pieces.count]
            } else {
                previous = nil
            }
            if var word = previous {
                if word.provisional && !provisional { word.settledAt = now }
                word.provisional = provisional
                return word
            }
            let birth = now.addingTimeInterval(Double(min(entering, 5)) * 0.026)
            entering += 1
            return TranscriptWord(text: piece, birth: birth, provisional: provisional)
        }
        deadline = value.reduceMotion ? .distantPast : words.map(\.animationEnd).max() ?? .distantPast
        animating = deadline > now
    }
}

private struct TranscriptWord: TextAttribute {
    static let entrance = 0.29
    static let cooldown = 0.48
    static let settle = 0.26

    let text: String
    let birth: Date
    var provisional: Bool
    var settledAt: Date?

    var animationEnd: Date {
        max(
            birth.addingTimeInterval(Self.entrance + Self.cooldown),
            settledAt?.addingTimeInterval(Self.settle) ?? .distantPast
        )
    }
}

private struct TranscriptRenderer: TextRenderer {
    let now: Date
    let accent: Color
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
                let cooling = reduceMotion ? 0 : 1 - progress((elapsed - TranscriptWord.entrance) / TranscriptWord.cooldown)
                let settling = word.settledAt.map { 1 - easeOut(now.timeIntervalSince($0) / TranscriptWord.settle) } ?? 0
                let chroma = word.provisional ? 1 : reduceMotion ? 0 : max(cooling, settling)
                var ink = context
                if arrival < 1 {
                    ink.translateBy(x: 5 * (1 - arrival), y: 6 * (1 - arrival))
                    ink.opacity *= 0.24 + 0.76 * arrival
                    ink.addFilter(.blur(radius: 3.2 * (1 - arrival)))
                }
                ink.addFilter(.colorMultiply(Color.primary.mix(with: accent, by: chroma)))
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
