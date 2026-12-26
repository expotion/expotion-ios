import ExpotionDesign
import Charts
import SwiftUI

struct WeightGraph: View {
    let snapshot: WeightSnapshot
    let range: WeightRange
    @Environment(\.expUsesLargeLayout) private var large
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private func pointLabel(_ point: WeightPoint) -> String {
        if range == .day { return range.axisLabel(for: point.date) }
        if range.bucket == .day {
            return point.date.formatted(.dateTime.day().month(.wide).locale(weightLocale))
        }
        return range.dateLabel(for: point.period)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            chart
            if large || voiceOver {
                DisclosureGroup {
                    ForEach(snapshot.points) { point in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(pointLabel(point)).expFont(.footnote).foregroundStyle(.secondary)
                            Text(weightValue(point.kg)).expFont(.body, weight: .semibold).monospacedDigit()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 6)
                        .accessibilityElement(children: .combine)
                    }
                } label: {
                    Text(L("Динамика веса"))
                        .expFont(.subheadline, weight: .semibold)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44)
                }
                .tint(ExpCalcStyle.link)
            }
        }
    }

    private var chart: some View {
        let green = ExpCalcStyle.green
        return Chart {
            ForEach(snapshot.points) { point in
                let date = pointLabel(point)
                LineMark(x: .value(L("Дата"), point.date), y: .value(L("Вес"), point.kg))
                    .foregroundStyle(green)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .accessibilityHidden(true)
                PointMark(x: .value(L("Дата"), point.date), y: .value(L("Вес"), point.kg))
                    .symbol {
                        Circle()
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                            .overlay { Circle().strokeBorder(green, lineWidth: 2) }
                            .frame(width: 9, height: 9)
                    }
                    .accessibilityLabel(date)
                    .accessibilityValue(weightValue(point.kg))
            }
        }
        .chartXScale(domain: snapshot.period.start...snapshot.period.end)
        .chartYScale(domain: snapshot.verticalDomain)
        .chartXAxis {
            AxisMarks(values: snapshot.ticks) { axis in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75, dash: [3, 4]))
                    .foregroundStyle(.secondary.opacity(0.35))
                AxisValueLabel(collisionResolution: .greedy) {
                    if let date = axis.as(Date.self) {
                        Text(range.axisLabel(for: date)).expFont(.caption2)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: large ? 3 : 4)) { axis in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75)).foregroundStyle(.secondary.opacity(0.25))
                AxisValueLabel {
                    if let value = axis.as(Double.self) {
                        Text(value.formatted(.number.precision(.fractionLength(1)))).expFont(.caption2)
                    }
                }
            }
        }
        .frame(height: large ? 280 : 210)
        .accessibilityLabel(L("График веса"))
    }
}
