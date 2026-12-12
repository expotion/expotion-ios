import Foundation
import Testing
import ExpotionDomain

@Test func legacyDayDecodesWithoutMealOrMode() throws {
    let entry = try JSONDecoder().decode(Entry.self, from: Data(#"{"id":"a","date":"2026-01-01","grams":150,"product":{"id":"b","name":"Рис"}}"#.utf8))
    #expect(entry.resolvedMeal == nil)
    #expect(entry.grams == 150)
    #expect(try JSONDecoder().decode(Entry.self, from: JSONEncoder().encode(entry)) == entry)
    let goals = try JSONDecoder().decode(Goals.self, from: Data(#"{"cal":2000,"prot":150,"fat":67,"carb":250}"#.utf8))
    #expect(goals.goalMode == .maintain)
}

@Test func scheduleUsesLocalTimeForEveryHour() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Almaty"))
    for hour in 0..<24 {
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: hour)))
        let expected: MealType = switch hour {
        case 4..<12: .breakfast
        case 12..<17: .lunch
        case 17..<22: .dinner
        default: .snack
        }
        #expect(MealType.allCases[MealSchedule.index(at: date, calendar: calendar)] == expected)
    }
}
