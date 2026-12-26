import ExpotionDesign
import SwiftUI

struct WaterTracker: View {
    let day: Date
    private let store: WaterDayStore
    private let onMutation: () -> Void
    private let onDismiss: () -> Void
    @AppStorage private var storedEntries: Data
    @AppStorage private var goal: Int
    @Binding private var showWater: Bool
    @State private var editor: WaterEditor?
    @State private var diaryEditor: WaterEditor?
    @Environment(RecordDeletionUndo.self) private var undo
    @Environment(\.dynamicTypeSize) private var textSize

    init(day: Date, userID: String?, showWater: Binding<Bool>, onMutation: @escaping () -> Void, onDismiss: @escaping () -> Void) {
        self.day = day
        self.onMutation = onMutation
        self.onDismiss = onDismiss
        _showWater = showWater
        let storage = WaterDayStore(day: day, userID: userID)
        store = storage
        _goal = AppStorage(wrappedValue: WaterVolume.defaultGoal, storage.goalKey, store: storage.defaults)
        _storedEntries = AppStorage(wrappedValue: Data(), storage.entriesKey, store: storage.defaults)
    }

    private var summary: WaterDaySummary {
        WaterDaySummary(data: storedEntries, goal: goal) { undo.isHidden(.water($0)) }
    }

    var body: some View {
        waterCard(summary, title: L("Вода"), openDetails: { showWater = true }) { diaryEditor = .entry }
        .sheet(isPresented: $showWater, onDismiss: onDismiss) {
            detail
                .presentationBackground(ExpCalcStyle.canvas)
                .presentationDragIndicator(.hidden)
        }
        .sheet(item: $diaryEditor, content: editorSheet)
    }

    private var detail: some View {
        let snapshot = summary
        let entries = snapshot.newestFirst
        return List {
            waterCard(snapshot, title: L("Выпито воды")) { editor = .entry }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

            if entries.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "drop")
                        .font(.system(size: 38, weight: .light))
                        .foregroundStyle(.blue)
                        .accessibilityHidden(true)
                    Text(Calendar.current.isDateInToday(day) ? L("Сегодня ещё нет записей о воде.") : L("За этот день нет записей о воде."))
                        .expFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else {
                Section {
                    ForEach(entries) { entry in
                        HStack {
                            Label {
                                Text(L("%@ мл", entry.milliliters.formatted()))
                            } icon: {
                                ExpSymbol("drop")
                                    .foregroundStyle(.blue)
                                    .accessibilityHidden(true)
                            }
                            Spacer(minLength: 12)
                            Text(entry.timeLabel).foregroundStyle(.secondary)
                        }
                        .expFont(.body)
                        .monospacedDigit()
                        .padding(.vertical, 8)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("water.entry.\(entry.milliliters)")
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(L("Удалить"), systemImage: "trash", role: .destructive) { remove(entry) }
                                .tint(.red)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(ExpCalcStyle.canvas.ignoresSafeArea())
        .safeAreaInset(edge: .top) {
            HStack {
                ExpIconButton(title: L("Назад"), icon: "chevron.left") { showWater = false }
                VStack(spacing: 3) {
                    Text(L("Вода")).expFont(.headline).accessibilityAddTraits(.isHeader)
                    Text(day.formatted(.dateTime.day().month(.wide).locale(Locale.current)))
                        .expFont(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                Menu {
                    Button(L("Цель по воде"), systemImage: "target") { editor = .goal }
                    Button(L("Другой объём"), systemImage: "drop") { editor = .entry }
                } label: {
                    ExpSymbol("slider.horizontal.3", weight: .semibold)
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .tint(.secondary)
                .accessibilityLabel(L("Настройки воды"))
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 8)
            .background(ExpCalcStyle.canvas)
        }
        .recordDeletionUndoBanner()
        .sheet(item: $editor, content: editorSheet)
    }

    private func vesselControls(onCustom: @escaping () -> Void) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: textSize.isAccessibilitySize ? 2 : 5), spacing: 8) {
            ForEach(WaterPreset.allCases) { preset in
                Button {
                    addEntry(milliliters: preset.rawValue, at: .now)
                } label: {
                    vesselLabel(title: L("%lld мл", preset.rawValue)) {
                        WaterVessel(preset: preset)
                            .stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                            .frame(width: preset.iconSize, height: preset.iconSize)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Добавить %lld мл", preset.rawValue))
                .accessibilityIdentifier("water.quick.\(preset.rawValue)")
            }
            Button(action: onCustom) {
                vesselLabel(title: L("Другой")) {
                    Image(systemName: "drop").font(.system(size: 22))
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Другой объём воды"))
        }
    }

    private func vesselLabel<Icon: View>(title: String, @ViewBuilder icon: () -> Icon) -> some View {
        VStack(spacing: 4) {
            icon()
                .frame(height: 31, alignment: .bottom)
                .accessibilityHidden(true)
            Text(title)
                .expFont(.caption2, weight: .semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(.blue)
        .frame(maxWidth: .infinity, minHeight: 54)
        .contentShape(Rectangle())
    }

    private func editorSheet(_ mode: WaterEditor) -> some View {
        WaterInput(mode: mode, goal: goal) { milliliters, time in
            if mode == .goal {
                goal = milliliters
                onMutation()
                return true
            }
            return addEntry(milliliters: milliliters, at: time)
        }
        .presentationBackground(ExpCalcStyle.canvas)
        .presentationDetents([.medium, .large])
    }

    private func remove(_ entry: WaterEntry) {
        let id = entry.id
        undo.schedule(.water(id), title: L("Запись о воде удалена")) {
            if try store.remove(id: id) { onMutation() }
        }
    }

    @discardableResult
    private func addEntry(milliliters: Int, at time: Date) -> Bool {
        do {
            try store.add(milliliters: milliliters, at: time)
            onMutation()
            return true
        } catch {
            return false
        }
    }

    private func waterCard(_ snapshot: WaterDaySummary, title: String, openDetails: (() -> Void)? = nil, onCustom: @escaping () -> Void) -> some View {
        let volumeSummary = L("%@ мл из %@ мл", snapshot.total.formatted(), snapshot.goal.formatted())
        return VStack(spacing: 12) {
            if let openDetails {
                Button(action: openDetails) {
                    progressCard(snapshot, title: title, showsChevron: true)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityValue(volumeSummary)
                .accessibilityIdentifier("water.summary")
            } else {
                progressCard(snapshot, title: title, showsChevron: false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(title)
                    .accessibilityValue(volumeSummary)
            }
            vesselControls(onCustom: onCustom)
        }
        .expCard(padding: ExpCalcStyle.diaryCardContentInset)
    }

    private func progressCard(_ snapshot: WaterDaySummary, title: String, showsChevron: Bool) -> some View {
        let volume = Text(L("%@ мл", snapshot.total.formatted()))
            .expFont(.title3, weight: .semibold)
            .monospacedDigit()
        let goalLabel = Text(L("из %@ мл", snapshot.goal.formatted()))
            .expFont(.caption)
            .foregroundStyle(.secondary)

        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label(title, fixedSymbol: "drop.fill", size: 16)
                    .expFont(.subheadline, weight: .semibold)
                    .foregroundStyle(.blue)
                if showsChevron {
                    Spacer(minLength: 8)
                    ExpSymbol("chevron.right", size: 15, weight: .semibold)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    volume
                    goalLabel
                }
                .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 3) {
                    volume
                    goalLabel
                }
            }
            DiaryProgressBar(fraction: snapshot.fraction, color: .blue)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
