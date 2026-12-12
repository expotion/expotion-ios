import Foundation

/// Accept a value after two matching observations. Expire fields independently
/// so moving the phone off a package cannot leave the last result on screen.
struct PackageScan {
    private enum Policy {
        static let nutrientLifetime: TimeInterval = 4
        static let nameLifetime: TimeInterval = 3
        static let minimumLetters = 2
        static let visibleNames = 5
    }

    private var previous = LabelNutrition()
    private var lastSeen: [WritableKeyPath<LabelNutrition, Double?>: Date] = [:]
    private(set) var nutrition = LabelNutrition()
    private(set) var names: [String] = []
    private var previousNames: [String] = []
    private var namesSeen = Date.distantPast

    mutating func receive(_ lines: [String], now: Date = .now) {
        let reading = LabelNutrition.parse(lines)
        let fields = [\LabelNutrition.calories, \.protein, \.fat, \.carbs]
        if fields.contains(where: { key in
            guard let old = nutrition[keyPath: key], let new = reading[keyPath: key] else { return false }
            return old != new && previous[keyPath: key] == new
        }) {
            nutrition = LabelNutrition()
            lastSeen.removeAll()
        }
        for key in fields {
            if let value = reading[keyPath: key], previous[keyPath: key] == value {
                nutrition[keyPath: key] = value
                lastSeen[key] = now
            } else if now.timeIntervalSince(lastSeen[key] ?? .distantPast) > Policy.nutrientLifetime {
                nutrition[keyPath: key] = nil
            }
        }
        previous = reading
        let candidates = lines.filter {
            $0.count <= ProductLimits.maxNameLength && $0.filter(\.isLetter).count >= Policy.minimumLetters &&
            $0.range(of: #"(?i)белк|жир|углевод|ккал|энергетич|ценность|состав|калори|protein|kcal|carbohyd|nutrition|saturated|sugars|fat\b"#, options: .regularExpression) == nil
        }
        let stable = candidates.filter { previousNames.contains($0) }
        if !stable.isEmpty {
            names = Array(stable.prefix(Policy.visibleNames))
            namesSeen = now
        } else if now.timeIntervalSince(namesSeen) > Policy.nameLifetime {
            names = []
        }
        previousNames = candidates
    }
}
