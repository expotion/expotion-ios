import CryptoKit
import Foundation
import Testing
@testable import ExpCalc

struct GuestCacheTests {
    private let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)

    private func file(_ prefix: String, _ id: String, environment: String = "test") -> URL {
        let key = SHA256.hash(data: Data("\(environment):\(id)".utf8))
            .map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: "\(prefix)-v1-\(key).json")
    }

    private func transfer() throws {
        try DiaryCache.mergeGuest(guestID: "guest", userID: "account", environment: "test", directory: directory)
    }

    @Test func retryMergesDistinctUnitsAndKeepsAccountChoices() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let meals = file("meal-types", "guest")
        let portions = file("product-servings", "guest")
        let savedMeals = file("meal-types", "account")
        let savedPortions = file("product-servings", "account")
        let existing = ProductServing(key: "piece", quantity: 1, grams: 15)
        let conflicting = ProductServing(key: "piece", quantity: 1, grams: 20)
        let extra = ProductServing(key: "custom:Пачка", quantity: 1, grams: 180)
        let encoder = JSONEncoder()
        try encoder.encode(["one": MealType.lunch, "old": .snack]).write(to: savedMeals)
        try encoder.encode(["a": [existing]]).write(to: savedPortions)
        let guestMeals = try encoder.encode(["one": MealType.dinner, "two": .breakfast])
        let guestPortions = try encoder.encode(["a": [conflicting, extra], "b": [extra]])
        let unrelated = [file("meal-types", "other"), file("meal-types", "guest", environment: "production")]
        for url in unrelated { try guestMeals.write(to: url) }

        // Recreate sources to simulate interruption after writing both targets.
        for _ in 0..<2 {
            try guestMeals.write(to: meals)
            try guestPortions.write(to: portions)
            try transfer()
        }
        try transfer()
        let decoder = JSONDecoder()
        let assignments = try decoder.decode([String: MealType].self, from: Data(contentsOf: savedMeals))
        let servings = try decoder.decode([String: [ProductServing]].self, from: Data(contentsOf: savedPortions))
        #expect(assignments == ["one": .lunch, "old": .snack, "two": .breakfast])
        #expect(servings == ["a": [existing, extra], "b": [extra]])
        #expect(!FileManager.default.fileExists(atPath: meals.path))
        #expect(!FileManager.default.fileExists(atPath: portions.path))
        for url in unrelated { #expect(try Data(contentsOf: url) == guestMeals) }
    }

    @Test func corruptServingsLeaveBothFilesAvailableForRetry() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = file("meal-types", "guest")
        let target = file("meal-types", "account")
        let damaged = file("product-servings", "account")
        let original = try JSONEncoder().encode(["one": MealType.dinner])
        try original.write(to: source)
        try Data("{}".utf8).write(to: file("product-servings", "guest"))
        try Data([0]).write(to: damaged)
        #expect(throws: DecodingError.self) { try transfer() }
        #expect(try Data(contentsOf: source) == original)
        #expect(try Data(contentsOf: damaged) == Data([0]))
        #expect(!FileManager.default.fileExists(atPath: target.path))
        try FileManager.default.removeItem(at: damaged)
        try transfer()
        #expect(try Data(contentsOf: target) == original)
    }
}
