import SwiftUI
import ExpotionDesign

struct GoalPaceView: View {
    let pace: GoalEstimate.Pace
    let target: Double?
    let change: (Double) -> Void
    private let colors: [Color] = [.secondary, ExpCalcStyle.green, .orange, Color(red: 1, green: 0.35, blue: 0.13), .red]

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(pace.title).foregroundStyle(colors[pace.band])
                Spacer()
                Text((pace.weekly > 0 ? "+" : "") + GoalsEditorModel.text(pace.weekly) + " кг/нед.")
            }.expFont(.subheadline, weight: .semibold).minimumScaleFactor(0.8)
            HStack {
                Text(pace.note)
                Spacer()
                Text(GoalsEditorModel.text(pace.percent) + "% веса")
            }.expFont(.caption).foregroundStyle(.secondary)
            Slider(value: Binding(get: { min(abs(pace.weekly), pace.maximum) }, set: { change(($0 * 20).rounded() / 20) }),
                   in: 0...pace.maximum, step: 0.05)
                .tint(.clear)
                .overlay {
                    GeometryReader { geo in
                        let width = max(0, geo.size.width - 30)
                        let stops = [0.0, 0.025] + pace.thresholds + [pace.maximum]
                        HStack(spacing: 0) {
                            ForEach(0..<5, id: \.self) { i in
                                colors[i].frame(width: width * (stops[i + 1] - stops[i]) / pace.maximum)
                            }
                        }
                        .frame(height: 7).clipShape(Capsule())
                        .mask {
                            HStack(spacing: 0) {
                                Rectangle().frame(width: max(0, width * min(abs(pace.weekly)/pace.maximum, 1) - 13))
                                Color.clear.frame(width: 26)
                                Rectangle()
                            }
                        }
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    }.allowsHitTesting(false)
                }
                .accessibilityLabel("Темп изменения веса").accessibilityIdentifier("goals.speed")
            if let days = pace.days(to: target),
               let end = Calendar.current.date(byAdding: .day, value: days, to: .now) {
                Text(target.map { "До \(GoalsEditorModel.text($0)) кг · \(days) дн." } ?? "На 1 кг · \(days) дн.")
                    .expFont(.footnote, weight: .medium)
                Text("По плану · " + end.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "ru_RU"))))
                    .expFont(.caption).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 10)
    }
}
