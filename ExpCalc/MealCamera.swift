import SwiftUI

nonisolated enum MealPhotoLabels {
    static let foodNames = [
        "apple": "Яблоко", "banana": "Банан", "orange": "Апельсин", "pear": "Груша",
        "grape": "Виноград", "strawberry": "Клубника", "watermelon": "Арбуз",
        "pineapple": "Ананас", "avocado": "Авокадо", "tomato": "Помидор",
        "potato": "Картофель", "cucumber": "Огурец", "carrot": "Морковь", "broccoli": "Брокколи",
        "salad": "Салат", "bread": "Хлеб", "sandwich": "Сэндвич", "hamburger": "Гамбургер",
        "pizza": "Пицца", "sushi": "Суши", "rice": "Рис", "pasta": "Макароны",
        "spaghetti": "Спагетти", "noodle": "Лапша", "soup": "Суп", "steak": "Стейк",
        "egg": "Яйцо", "cheese": "Сыр", "cake": "Торт", "cookie": "Печенье", "ice_cream": "Мороженое",
        "pancake": "Блины", "waffle": "Вафли", "croissant": "Круассан", "coffee": "Кофе"
    ]
}

extension LabelNutrition {
    var hasValues: Bool { calories != nil || protein != nil || fat != nil || carbs != nil }
}

/// Accept a value after two matching observations. Expire fields independently
/// so moving the phone off a package cannot leave the last result on screen.
struct PackageScan {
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
            } else if now.timeIntervalSince(lastSeen[key] ?? .distantPast) > 4 {
                nutrition[keyPath: key] = nil
            }
        }
        previous = reading
        let candidates = lines.filter {
            $0.count <= 53 && $0.filter(\.isLetter).count >= 2 &&
            $0.range(of: #"(?i)белк|жир|углевод|ккал|энергетич|ценность|состав|калори|protein|kcal|carbohyd|nutrition|saturated|sugars|fat\b"#, options: .regularExpression) == nil
        }
        let stable = candidates.filter { previousNames.contains($0) }
        if !stable.isEmpty {
            names = Array(stable.prefix(5))
            namesSeen = now
        } else if now.timeIntervalSince(namesSeen) > 3 {
            names = []
        }
        previousNames = candidates
    }
}

struct PackageReadout: View {
    let scan: PackageScan
    let apply: (LabelNutrition) -> Void
    let selectName: ((String) -> Void)?

    var body: some View {
        let values = scan.nutrition
        Group {
            if values.hasValues {
                Button { apply(values) } label: {
                    VStack(spacing: 5) {
                        HStack(spacing: 12) {
                            value("ккал", values.calories)
                            value("Б", values.protein)
                            value("Ж", values.fat)
                            value("У", values.carbs)
                        }
                        Label("Заполнить на 100 г", fixedSymbol: "checkmark", size: 12)
                            .font(.caption.weight(.medium))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("camera.applyNutrition")
            } else if let selectName, let first = scan.names.first {
                Menu {
                    ForEach(Array(scan.names.enumerated()), id: \.offset) { _, name in
                        Button(name) { selectName(name) }
                    }
                } label: {
                    Label(first, fixedSymbol: "text.viewfinder")
                        .lineLimit(1)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                } primaryAction: { selectName(first) }
                .accessibilityIdentifier("camera.readName")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .glassEffect(.regular.tint(.black.opacity(0.65)).interactive(), in: .rect(cornerRadius: 20))
        .environment(\.colorScheme, .dark)
    }

    private func value(_ label: String, _ amount: Double?) -> some View {
        VStack(spacing: 1) {
            Text(amount.map { diaryNumber($0, digits: 0...2) } ?? "—")
                .font(.headline.monospacedDigit())
                .foregroundStyle(amount == nil ? Color.secondary : Color.mint)
                .contentTransition(.numericText())
                .animation(.easeOut(duration: 0.18), value: amount)
            Text(label).font(.caption2.weight(.medium))
        }
        .lineLimit(1).minimumScaleFactor(0.7)
    }
}
