import SwiftUI
import WidgetKit

struct HomeDiaryView: View {
    let entry: HomeEntry
    private var data: HomeData { entry.data }
    private var tall: Bool { entry.tall }
    private var nutrition: NutritionSnapshot { entry.nutrition }
    private let names = ["Завтрак", "Обед", "Ужин", "Перекус"]
    private let routes: [NutritionShortcut] = [.breakfast, .lunch, .dinner, .snack]

    var body: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / 350, geo.size.height / (tall ? 535 : 350))
            let gap = (tall ? 11 : 7) * scale
            VStack(spacing: gap) {
                if tall {
                    HStack {
                        Text("Сегодня").font(.system(size: 19, weight: .bold))
                        Spacer()
                        if nutrition.calorieGoal > 0 {
                            let delta = nutrition.calorieGoal - nutrition.calories
                            Text(delta >= 0 ? "Осталось \(integer(delta)) ккал" : "Сверх цели \(integer(-delta)) ккал")
                                .foregroundStyle(.secondary)
                        }
                    }.frame(height: 22 * scale)
                }
                stats(scale).frame(height: (tall ? 96 : 82) * scale)
                HStack(spacing: 0) {
                    ForEach(entry.tabs, id: \.self) { tab in
                        Button(intent: ChooseHomePage(tab, key: entry.key)) {
                            Text(tab.label)
                                .font(.system(size: 13, weight: entry.page == tab ? .semibold : .medium))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background {
                                    if entry.page == tab {
                                        Capsule().fill(Color(uiColor: .secondarySystemGroupedBackground))
                                            .shadow(color: .black.opacity(0.1), radius: 2, y: 1)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .accessibilityAddTraits(entry.page == tab ? .isSelected : [])
                    }
                }
                .padding(2).background(.primary.opacity(0.08), in: Capsule()).frame(height: 32 * scale)
                GeometryReader { middle in
                    switch entry.page {
                    case .weight: weight
                    case .routine: routines(height: middle.size.height, scale: scale)
                    default: meals
                    }
                }
                if tall || entry.footer == .week {
                    week.frame(height: (tall ? 76 : 61) * scale)
                }
                if entry.footer != .week {
                    footer.frame(height: (tall ? 45 : 40) * scale)
                }
            }
            .padding(16 * scale)
            .font(.system(size: 13, weight: .medium))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
            .buttonStyle(.plain)
        }
    }

    private func integer(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)))
    }

    private func stats(_ scale: CGFloat) -> some View {
        let diameter = (tall ? 96 : 80) * scale
        return HStack(spacing: 16 * scale) {
            CalorieRing(nutrition: nutrition, compact: false).frame(width: diameter, height: diameter)
            VStack(spacing: 4 * scale) {
                macro("Белки", nutrition.protein, nutrition.proteinGoal, .green)
                macro("Жиры", nutrition.fat, nutrition.fatGoal, .orange)
                macro("Углеводы", nutrition.carbs, nutrition.carbGoal, .purple)
            }
        }
    }

    private func macro(_ name: String, _ amount: Double, _ goal: Double, _ color: Color) -> some View {
        MacroBar(label: name, name: name, value: amount, goal: goal,
                 mode: nutrition.goalMode, color: color, compact: false)
    }

    private var meals: some View {
        VStack(spacing: 0) {
            ForEach(0..<4, id: \.self) { i in
                let meal = data.meals[i]
                if i > 0 { Divider() }
                Link(destination: routes[i].url) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(names[i]).font(.system(size: tall ? 16 : 14, weight: .semibold))
                            if tall {
                                Text(meal.names.isEmpty ? "Нет записей" : meal.names.joined(separator: ", "))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 4)
                        if !meal.names.isEmpty {
                            Text("\(integer(meal.calories)) ккал").layoutPriority(1)
                        } else if !tall { Text("Нет записей").foregroundStyle(.secondary) }
                    }
                    .frame(maxHeight: .infinity).contentShape(Rectangle())
                }
            }
        }
    }

    private func routines(height: CGFloat, scale: CGFloat) -> some View {
        let row = (tall ? 32.0 : 26.0) * scale
        let capacity = max(1, Int((height - 20 * scale) / row))
        return VStack(alignment: .leading, spacing: 0) {
            Link(destination: NutritionShortcut.routine.url) {
                HStack {
                    Text("Выполнено").fontWeight(.semibold)
                    Spacer()
                    Text("\(data.tasks.filter(\.completed).count) из \(data.tasks.count) ›").foregroundStyle(.secondary)
                }.frame(height: 20 * scale)
            }
            ForEach(data.tasks.prefix(capacity)) { task in
                Group {
                    if #available(iOS 27, *) {
                        Button(intent: HomeTaskIntent(day: data.day, id: task.id, completed: !task.completed, sessionID: data.sessionID)) {
                            taskLabel(task)
                        }
                    } else {
                        Link(destination: NutritionShortcut.routine.url) { taskLabel(task) }
                    }
                }.frame(height: row)
            }
            if data.tasks.count < capacity {
                Link(destination: NutritionShortcut.addRoutine.url) {
                    Label("Добавить рутину", systemImage: "plus").foregroundStyle(.green)
                        .frame(maxWidth: .infinity, alignment: .leading).frame(height: row)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func taskLabel(_ task: HomeTask) -> some View {
        HStack(spacing: 8) {
            Image(systemName: task.completed ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(task.completed ? Color.green : .secondary).font(.system(size: 17))
            Text(task.title).strikethrough(task.completed).foregroundStyle(task.completed ? .secondary : .primary)
                .font(.system(size: tall ? 15 : 14))
            Spacer(minLength: 0)
        }.contentShape(Rectangle())
    }

    private func weekday(_ index: Int) -> String {
        let date = Calendar.current.date(byAdding: .day, value: index - 6, to: entry.date) ?? entry.date
        return date.formatted(.dateTime.locale(Locale(identifier: "ru_RU")).weekday(.abbreviated))
    }

    private var week: some View {
        let logged = data.week.compactMap { $0 }
        let maxValue = max(1, logged.max() ?? 0)
        return VStack(spacing: 3) {
            Divider()
            HStack {
                Text("За 7 дней").fontWeight(.semibold)
                Spacer()
                if logged.isEmpty {
                    Text("Нет записей").foregroundStyle(.secondary)
                } else {
                    Text("В среднем \(integer(logged.reduce(0, +) / Double(logged.count))) ккал").foregroundStyle(.secondary)
                }
            }.font(.system(size: 12))
            HStack(spacing: 8) {
                ForEach(0..<7, id: \.self) { i in
                    let value = data.week[i]
                    VStack(spacing: 2) {
                        GeometryReader { geo in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(i == 6 && value != nil ? Color.green : Color.secondary.opacity(0.22))
                                .frame(width: geo.size.width * 0.7, height: max(2, geo.size.height * (value ?? 0) / maxValue))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        }
                        Text(weekday(i)).font(.system(size: 10)).foregroundStyle(.secondary)
                    }.accessibilityElement(children: .ignore).accessibilityLabel(weekday(i))
                        .accessibilityValue(value.map { "\(integer($0)) ккал" } ?? "Нет записей")
                }
            }
        }
    }

    private var weight: some View {
        let values = data.weights.compactMap { $0 }
        let low = values.min() ?? 0
        let high = values.max() ?? 0
        return VStack(spacing: 3) {
            Link(destination: NutritionShortcut.weight.url) {
                HStack {
                    if let last = values.last {
                        Text("\(last.formatted(.number.precision(.fractionLength(1)))) кг").font(.system(size: 17, weight: .semibold))
                    } else { Text("Записать вес").foregroundStyle(.green) }
                    Spacer()
                    Text("За 7 дней").foregroundStyle(.secondary)
                }
            }
            GeometryReader { geo in
                let points = (0..<7).compactMap { i -> CGPoint? in
                    guard let v = data.weights[i] else { return nil }
                    let ratio = high == low ? 0.5 : (high - v) / (high - low)
                    return CGPoint(x: geo.size.width * (Double(i) + 0.5) / 7, y: 5 + ratio * (geo.size.height - 10))
                }
                Path { path in path.addLines(points) }.stroke(.green, lineWidth: 2)
                ForEach(points.indices, id: \.self) { i in
                    Circle().fill(.background).stroke(.green, lineWidth: 2).frame(width: 6, height: 6).position(points[i])
                }
                if points.isEmpty {
                    Text("Нет замеров за неделю").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in Text(weekday(i)).frame(maxWidth: .infinity) }
            }.font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var footer: some View {
        if entry.footer == .water {
            HStack {
                Link(destination: NutritionShortcut.water.url) {
                    VStack(alignment: .leading) {
                        HStack(spacing: 4) {
                            Image(systemName: "drop.fill").foregroundStyle(.blue)
                            Text("\(integer(data.water)) мл").foregroundStyle(.blue)
                            Text("из \(integer(data.waterGoal)) мл").foregroundStyle(.secondary)
                        }
                        ProgressView(value: min(1, data.water / max(data.waterGoal, 1))).tint(.blue)
                    }
                }
                if #available(iOS 27, *) {
                    Button(intent: HomeDrinkIntent(day: data.day, sessionID: data.sessionID)) { drink }
                } else { Link(destination: NutritionShortcut.water.url) { drink } }
            }
        } else {
            HStack(spacing: 7) {
                if entry.footer == .search {
                    action(.more, "ellipsis", "Ещё")
                    Link(destination: NutritionShortcut.meal.url) {
                        Text("Поиск продукта").foregroundStyle(.secondary).padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            .background(.primary.opacity(0.07), in: Capsule())
                    }
                    action(.voice, "mic", "Голос")
                } else {
                    Link(destination: NutritionShortcut.meal.url) {
                        Label("Добавить приём", systemImage: "plus").fontWeight(.semibold).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color(red: 0, green: 0.66, blue: 0.29), in: Capsule())
                    }
                    if data.expert { action(.weight, "scalemass", "Записать вес") }
                    action(.voice, "mic", "Голос")
                    action(.barcode, "barcode.viewfinder", "Штрихкод")
                }
            }
        }
    }

    private var drink: some View {
        Text("+ 250 мл").foregroundStyle(.blue).padding(.horizontal, 12).frame(maxHeight: .infinity)
            .background(.blue.opacity(0.12), in: Capsule())
    }

    private func action(_ route: NutritionShortcut, _ symbol: String, _ title: String) -> some View {
        Link(destination: route.url) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium))
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.primary.opacity(0.07), in: Circle())
        }.aspectRatio(1, contentMode: .fit).accessibilityLabel(title)
    }
}
