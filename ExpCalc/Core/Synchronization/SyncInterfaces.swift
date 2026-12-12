import Foundation

protocol DiaryStorage: StorageIdentity {
    var diary: DiaryCache { get }
}

protocol ConnectionState: Sendable {
    var isOffline: Bool { get async }
}

protocol MetricSending: Sendable {
    func sendMetric(_ change: MetricChange, timeout: TimeInterval) async throws -> MetricChange
}

protocol RoutineReconciliationReading: Sendable {
    func remoteRoutineDays(from: String, to: String) async throws -> [RoutineDay]
}

protocol MetricSyncScope: StorageIdentity, ConnectionState {
    associatedtype Metrics: MetricSending
    associatedtype Routines: RoutineReconciliationReading
    var managedConnection: Bool { get }
    var metricRemote: Metrics { get }
    var routineRepository: Routines { get }
}

protocol RecipePublishing: Sendable {
    func recipes() async throws -> [Recipe]
    func createRecipe(_ draft: RecipeDraft) async throws -> Recipe
}

protocol RecipeSyncScope: DiaryStorage, ConnectionState {
    associatedtype Recipes: RecipePublishing
    var onlineOnly: Self { get }
    var recipeRepository: Recipes { get }
}

protocol ProductPublishing: Sendable {
    func resolveBarcode(_ barcode: String) async throws -> Product?
    func searchProducts(query: String, limit: Int) async throws -> [Product]
    func createProduct(_ draft: ProductDraft) async throws -> Product
}

protocol DiaryPublishing: Sendable {
    func entries(date: String) async throws -> [Entry]
    func addEntry(productID: String, grams: Double, date: String, meal: MealType) async throws -> Entry
    func updateEntry(id: String, grams: Double, productID: String?, mealType: MealType?) async throws -> Entry
    func deleteEntry(id: String, date: String) async throws
}

protocol FoodSyncScope: DiaryStorage {
    associatedtype Products: ProductPublishing
    associatedtype Diary: DiaryPublishing
    var productRepository: Products { get }
    var diaryRepository: Diary { get }
}

typealias SyncScope = FoodSyncScope & RecipeSyncScope & MetricSyncScope
