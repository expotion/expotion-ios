import SwiftUI
import WidgetKit

struct HomeDiaryView: View {
    let entry: HomeEntry
    private var data: HomeData { entry.data }
    private var tall: Bool { entry.tall }
    private var nutrition: NutritionSnapshot { entry.nutrition }
    var body: some View {
        switch entry.family {
        case .systemSmall: small
        case .systemMedium: medium
        case .systemExtraLarge: wide
        default: diary
        }
    }

    private var diary: some View {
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
                selector.frame(height: 32 * scale)
                center(scale)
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

    private var selector: some View {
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
        .padding(2).background(.primary.opacity(0.08), in: Capsule())
    }

    private func center(_ scale: CGFloat) -> some View {
        GeometryReader { middle in
            switch entry.page {
            case .weight: weight
            case .routine: routines(height: middle.size.height, scale: scale)
            default: meals
            }
        }
    }

    private func integer(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)))
    }

    private func stats(_ scale: CGFloat) -> some View {
        let diameter = (tall ? 96 : 80) * scale
        return HStack(spacing: 16 * scale) {
            CalorieRing(nutrition: nutrition, compact: false,
                        lineWidth: tall ? diameter * CalorieRing.homeStrokeRatio : nil)
                .frame(width: diameter, height: diameter)
            VStack(spacing: (tall ? 10 : 4) * scale) {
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
                Link(destination: HomeEntry.routes[i].url) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(HomeEntry.names[i]).font(.system(size: tall ? 16 : 14, weight: .semibold))
                            if tall {
                                Text(meal.names.isEmpty ? "Нет записей" : meal.names.joined(separator: ", "))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 4)
                        if !meal.names.isEmpty {
                            Text("\(integer(meal.calories)) ккал").layoutPriority(1)
                        } else if !tall { Text("Нет записей").foregroundStyle(.secondary) }
                        plusIcon

                    }
                    .frame(maxHeight: .infinity).contentShape(Rectangle())
                    .accessibilityHint("Добавить продукт")
                }
            }
        }
    }

    private func routines(height: CGFloat, scale: CGFloat) -> some View {
        let row = (tall ? 32.0 : 26.0) * scale
        // WidgetKit can propose zero width or height during a size transition.
        // Leave room for at most the tasks and the add action.
        let slots = row > 0 ? (height - 20 * scale) / row : 0
        let capacity = slots.isFinite ? Int(min(Double(data.tasks.count + 1), max(0, slots))) : 0
        return VStack(alignment: .leading, spacing: 0) {
            Link(destination: NutritionShortcut.routine.url) {
                HStack {
                    Text("Действия:").fontWeight(.semibold)
                    Spacer()
                    Text("\(data.tasks.filter(\.completed).count) из \(data.tasks.count) ›").foregroundStyle(.secondary)
                }.frame(height: 20 * scale)
            }
            ForEach(data.tasks.prefix(capacity)) { task in
                Toggle(isOn: task.completed, intent: HomeTaskIntent(
                    day: data.day, id: task.id, sessionID: data.sessionID
                )) {
                    Text(task.title).font(.system(size: tall ? 15 : 14))
                }
                .toggleStyle(TaskToggleStyle(height: row))
            }
            if capacity > data.tasks.count {
                Link(destination: NutritionShortcut.addRoutine.url) {
                    Label("Добавить рутину", systemImage: "plus").foregroundStyle(.green)
                        .frame(maxWidth: .infinity, alignment: .leading).frame(height: row)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private struct TaskToggleStyle: ToggleStyle {
        let height: CGFloat

        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 8) {
                Image(systemName: configuration.isOn ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(configuration.isOn ? Color.green : .secondary)
                    .font(.system(size: 17))
                configuration.label.strikethrough(configuration.isOn)
                    .foregroundStyle(configuration.isOn ? .secondary : .primary)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .contentShape(Rectangle())
        }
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
        let series = data.weightSeries(entry.weightPeriod)
        let values = series.compactMap { $0 }
        let untimed = entry.weightPeriod == .day && values.isEmpty ? data.weights.last ?? nil : nil
        return VStack(spacing: 3) {
            HStack(spacing: 10) {
                if let last = values.last ?? untimed {
                    Text("\(last.formatted(.number.precision(.fractionLength(1)))) кг")
                        .font(.system(size: 17, weight: .semibold))
                } else { Text("Вес").fontWeight(.semibold) }
                Spacer(minLength: 0)
                Button(intent: ChooseWeightPeriod(key: entry.key, period: entry.choosingPeriod ? entry.weightPeriod : nil)) {
                    HStack(spacing: 4) {
                        Text(entry.weightPeriod.title)
                        Image(systemName: entry.choosingPeriod ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(.secondary).frame(minHeight: 28).contentShape(Rectangle())
                }
                Link(destination: NutritionShortcut.weight.url) { plusIcon }
                    .accessibilityLabel("Добавить вес")
            }
            if entry.choosingPeriod {
                VStack(spacing: 4) {
                    periodRow(.day, .week)
                    periodRow(.month, .sixMonths)
                }
                .frame(maxHeight: 104)
                .frame(maxHeight: .infinity)
            } else if values.isEmpty {
                Text(untimed == nil ? "Нет замеров за этот период" : "Замер без времени")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                weightChart(series, low: values.min() ?? 0, high: values.max() ?? 0)
            }
        }
    }

    private func periodRow(_ first: HomeWeightPeriod, _ second: HomeWeightPeriod) -> some View {
        HStack(spacing: 5) {
            ForEach([first, second], id: \.self) { period in
                let selected = entry.weightPeriod == period
                Button(intent: ChooseWeightPeriod(key: entry.key, period: period)) {
                    Text(period.title)
                        .fontWeight(selected ? .semibold : .medium)
                        .foregroundStyle(selected ? Color.green : .primary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(selected ? Color.green.opacity(0.13) : Color.primary.opacity(0.06), in: Capsule())
                        .contentShape(Rectangle())
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func weightChart(_ series: [Double?], low: Double, high: Double) -> some View {
        let ticks = entry.weightPeriod.ticks
        return GeometryReader { geo in
            let inset = geo.size.width / Double(2 * ticks.count)
            let step = (geo.size.width - 2 * inset) / Double(max(1, series.count - 1))
            let points = series.indices.compactMap { i -> CGPoint? in
                guard let v = series[i] else { return nil }
                let ratio = high == low ? 0.5 : (high - v) / (high - low)
                return CGPoint(x: inset + Double(i) * step, y: 5 + ratio * max(0, geo.size.height - 28))
            }
            Path { path in path.addLines(points) }.stroke(.green, lineWidth: 2)
            ForEach(points.indices, id: \.self) { i in
                Circle().fill(.background).stroke(.green, lineWidth: 2).frame(width: 6, height: 6).position(points[i])
            }
            ForEach(ticks, id: \.self) { i in
                Text(weightTick(i)).font(.system(size: 11)).foregroundStyle(.secondary)
                    .position(x: inset + Double(i) * step, y: geo.size.height - 7)
            }
        }
    }

    private func weightTick(_ i: Int) -> String {
        let calendar = Calendar.current
        switch entry.weightPeriod {
        case .day: return String(format: "%02d:00", i)
        case .week: return weekday(i)
        case .month:
            let date = calendar.date(byAdding: .day, value: i - 29, to: entry.date) ?? entry.date
            return date.formatted(.dateTime.locale(Locale(identifier: "ru_RU")).day().month(.twoDigits))
        case .sixMonths:
            let date = calendar.date(byAdding: .month, value: i - 5, to: entry.date) ?? entry.date
            return date.formatted(.dateTime.locale(Locale(identifier: "ru_RU")).month(.abbreviated))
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

extension HomeEntry {
    static let names = ["Завтрак", "Обед", "Ужин", "Перекус"]
    static let routes: [NutritionShortcut] = [.breakfast, .lunch, .dinner, .snack]

    var mealIndex: Int {
        switch Calendar.current.component(.hour, from: date) {
        case 4..<12: 0
        case 12..<17: 1
        case 17..<22: 2
        default: 3
        }
    }

    var destination: NutritionShortcut {
        guard family == .systemSmall else { return .diary }
        switch smallContent {
        case .meal: return Self.routes[mealIndex]
        case .weight: return .weight
        case .calories: return .meal
        }
    }
}

private extension HomeDiaryView {
    var plusIcon: some View {
        Image(systemName: "plus.circle")
            .font(.system(size: tall ? 24 : 21, weight: .regular))
            .foregroundStyle(.green).accessibilityHidden(true)
    }

    var mealTotal: String {
        let meal = data.meals[entry.mealIndex]
        return meal.names.isEmpty ? "Нет записей" : "\(integer(meal.calories)) ккал"
    }

    var small: some View {
        VStack(alignment: .leading, spacing: 5) {
            if entry.smallContent == .calories {
                GeometryReader { geo in
                    let size = min(geo.size.width, geo.size.height)
                    let progress = nutrition.calorieProgress
                    ZStack {
                        CalorieProgressRing(progress: progress, width: size * CalorieRing.homeStrokeRatio,
                                            track: .secondary.opacity(0.15),
                                            baseStyle: Color(red: 0, green: 0.71, blue: 0.32))
                        VStack(spacing: size * 0.012) {
                            Image(systemName: "plus")
                                .font(.system(size: size * 0.155, weight: .semibold))
                                .foregroundStyle(Color(red: 0, green: 0.68, blue: 0.31))
                            Text("\(integer(progress.ratio * 100))%")
                                .font(.system(size: size * 0.225, weight: .bold))
                            Text("\(integer(nutrition.calories)) ккал")
                                .font(.system(size: size * 0.092, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: size * 0.63)
                        .padding(.bottom, size * 0.034)
                        .monospacedDigit()
                        .minimumScaleFactor(0.55)
                    }
                    .frame(width: size, height: size)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("Добавить приём пищи")
                }
                let delta = nutrition.calorieGoal - nutrition.calories
                Text(delta >= 0 ? "Осталось \(integer(delta)) ккал" : "Сверх цели \(integer(-delta)) ккал")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            } else {
                let isWeight = entry.smallContent == .weight
                Text(isWeight ? "Вес" : HomeEntry.names[entry.mealIndex]).font(.system(size: 17, weight: .semibold))
                Spacer(minLength: 0)
                let last = data.weights.compactMap { $0 }.last
                Text(isWeight ? last.map { "\($0.formatted(.number.precision(.fractionLength(1)))) кг" } ?? "Нет замеров" : mealTotal)
                    .font(.system(size: 24, weight: .bold)).monospacedDigit()
                Spacer(minLength: 0)
                Label("Добавить", systemImage: "plus")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 34)
                    .background(Color(red: 0, green: 0.66, blue: 0.29), in: Capsule())
            }
        }.padding(14).lineLimit(1).minimumScaleFactor(0.65)
    }

    var medium: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / 340, geo.size.height / 158)
            VStack(spacing: 5) {
                HStack(spacing: 7) {
                    Link(destination: HomeEntry.routes[entry.mealIndex].url) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(HomeEntry.names[entry.mealIndex]).font(.system(size: 16, weight: .semibold))
                            Text(mealTotal).font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    action(.voice, "mic", "Голос")
                    action(.barcode, "barcode.viewfinder", "Штрихкод")
                    Link(destination: HomeEntry.routes[entry.mealIndex].url) {
                        Image(systemName: "plus").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 38 * scale, height: 38 * scale).background(.green, in: Circle())
                    }.accessibilityLabel("Добавить продукт")
                }.frame(height: 38 * scale)
                stats(scale).frame(maxHeight: .infinity)
            }.padding(.horizontal, 16 * scale).padding(.vertical, 11 * scale)
                .buttonStyle(.plain).lineLimit(1).minimumScaleFactor(0.75)
        }
    }

    var wide: some View {
        HStack(spacing: 20) {
            VStack(spacing: 12) {
                stats(1).frame(height: 85)
                week
                if entry.footer != .week { footer.frame(height: 42) }
            }
            Divider()
            VStack(spacing: 12) {
                selector.frame(height: 34)
                center(1)
            }
        }.padding(18).font(.system(size: 14, weight: .medium))
            .buttonStyle(.plain).lineLimit(1).minimumScaleFactor(0.75)
    }
}

private extension HomeWeightPeriod {
    var title: String {
        switch self {
        case .day: "За день"
        case .week: "За неделю"
        case .month: "За месяц"
        case .sixMonths: "За 6 месяцев"
        }
    }

    var ticks: [Int] {
        switch self {
        case .day: [0, 6, 12, 18, 23]
        case .week: Array(0..<7)
        case .month: [0, 7, 14, 21, 29]
        case .sixMonths: Array(0..<6)
        }
    }
}
