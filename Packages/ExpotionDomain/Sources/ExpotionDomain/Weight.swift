import Foundation

public struct Weight: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let kg: Double
    public let date: String
    public var time: String? = nil

    public init(
        id: String,
        kg: Double,
        date: String,
        time: String? = nil
    ) {
        self.id = id
        self.kg = kg
        self.date = date
        self.time = time
    }
}
