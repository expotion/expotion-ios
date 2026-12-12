import Foundation
import Testing
@testable import ExpCalc

struct WeightSnapshotTests {
    @Test func measurementsStaySeparateAndShowSignedRate() throws {
        let day = "2026-12-10"
        let anchor = try #require(DiaryDay.date(day))
        let rows = [
            Weight(id: "late", kg: 73, date: day, time: "09:30"),
            Weight(id: "early", kg: 74, date: day, time: "07:00"),
            Weight(id: "middle", kg: 73.8, date: day, time: "07:10"),
            Weight(id: "legacy", kg: 75, date: day),
            Weight(id: "other", kg: 65, date: "2026-12-09", time: "18:00")
        ]
        let chart = WeightSnapshot(weights: rows, range: .day, date: anchor)
        #expect(chart.points.map(\.kg) == [74, 73.8, 73])
        #expect(chart.points[1].date.timeIntervalSince(chart.points[0].date) == 600)
        #expect(chart.hourlyChange == -0.4)
        #expect(WeightSnapshot(weights: rows, range: .week, date: anchor).points.count == 2)
        #expect(WeightSnapshot(weights: [rows[0]], range: .day, date: anchor).hourlyChange == nil)
    }

    @Test func midnightAndUntimedRecordsAreDifferent() throws {
        let day = "2026-12-10"
        let rows = [Weight(id: "old", kg: 71, date: day),
                    Weight(id: "midnight", kg: 72, date: day, time: "00:00"),
                    Weight(id: "bad", kg: 73, date: day, time: "24:10")]
        let chart = WeightSnapshot(weights: rows, range: .day, date: try #require(DiaryDay.date(day)))
        #expect(chart.points.map(\.kg) == [72])
        #expect(chart.points.first?.date == chart.period.start)
        #expect(chart.hourlyChange == nil)
    }
}
