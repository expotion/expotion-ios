import Foundation
import Testing
@testable import ExpCalc

struct PackageScanTests {
    @MainActor @Test func requiresConfirmationAndExpiresReadings() {
        var scan = PackageScan()
        let now = Date()
        let values = ["На 100 г", "Калорийность 245 ккал", "Белки 10 г", "Жиры 5 г", "Углеводы 40 г"]
        scan.receive(values, now: now)
        #expect(!scan.nutrition.hasValues)
        scan.receive(values, now: now.addingTimeInterval(0.5))
        #expect(scan.nutrition == LabelNutrition(calories: 245, protein: 10, fat: 5, carbs: 40))
        scan.receive([], now: now.addingTimeInterval(5))
        #expect(!scan.nutrition.hasValues)
    }

    @MainActor @Test func changedLabelResetsPreviousValues() {
        var scan = PackageScan()
        for _ in 0..<2 { scan.receive(["На 100 г", "Белки 10 г", "Жиры 5 г"]) }
        for _ in 0..<2 { scan.receive(["На 100 г", "Белки 6 г"]) }
        #expect(scan.nutrition == LabelNutrition(protein: 6))
    }
}
