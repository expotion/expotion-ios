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
    @Environment(\.expUsesLargeLayout) private var large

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
        .accessibilityHidden(showWater)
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
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else {
                Section {
                    ForEach(entries) { entry in
                        entryRow(entry)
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
                    Text(L("Вода")).expFont(.headline)
                    Text(day.formatted(.dateTime.day().month(.wide).locale(Locale.current)))
                        .expFont(.caption).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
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
                .accessibilityIdentifier("water.settings")
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 8)
            .background(ExpCalcStyle.canvas)
        }
        .recordDeletionUndoBanner()
        .sheet(item: $editor, content: editorSheet)
    }

    private func entryRow(_ entry: WaterEntry) -> some View {
        let volume = Text(L("%@ мл", entry.milliliters.formatted()))
        let time = Text(entry.timeLabel).foregroundStyle(.secondary)
        return HStack(spacing: 10) {
            ExpSymbol("drop").foregroundStyle(.blue).accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack { volume; Spacer(minLength: 12); time }
                VStack(alignment: .leading, spacing: 4) { volume; time }
            }
        }
        .expFont(.body)
        .monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("water.entry.\(entry.milliliters)")
    }

    @ViewBuilder private func vesselControls(onCustom: @escaping () -> Void) -> some View {
        if large {
            wrappedControls(onCustom: onCustom)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    ForEach(WaterPreset.allCases) { presetButton($0) }
                    customButton(onCustom)
                }
                wrappedControls(onCustom: onCustom)
            }
        }
    }

    private func wrappedControls(onCustom: @escaping () -> Void) -> some View {
        ViewThatFits(in: .horizontal) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    presetButton(.small)
                    presetButton(.glass)
                }
                HStack(spacing: 8) {
                    presetButton(.mug)
                    presetButton(.bottle)
                }
                customButton(onCustom, inline: true)
            }
            VStack(spacing: 8) {
                ForEach(WaterPreset.allCases) { presetButton($0, inline: true) }
                customButton(onCustom, inline: true)
            }
        }
    }

    private func presetButton(_ preset: WaterPreset, inline: Bool = false) -> some View {
        Button {
            addEntry(milliliters: preset.rawValue, at: .now)
        } label: {
            vesselLabel(title: L("%lld мл", preset.rawValue), inline: inline) {
                WaterVessel(preset: preset)
                    .stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                    .frame(width: preset.iconSize, height: preset.iconSize)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Добавить %lld мл", preset.rawValue))
        .accessibilityIdentifier("water.quick.\(preset.rawValue)")
    }

    private func customButton(_ action: @escaping () -> Void, inline: Bool = false) -> some View {
        Button(action: action) {
            vesselLabel(title: L("Другой"), inline: inline) {
                ExpSymbol("drop", size: 22)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Другой объём воды"))
    }

    private func vesselLabel<Icon: View>(title: String, inline: Bool, @ViewBuilder icon: () -> Icon) -> some View {
        let layout = inline ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 4))
        return layout {
            icon()
                .frame(width: 31, height: 31, alignment: inline ? .center : .bottom)
                .accessibilityHidden(true)
            Text(title)
                .expFont(.caption2, weight: .semibold)
                .fixedSize(horizontal: !inline, vertical: true)
        }
        .foregroundStyle(.blue)
        .frame(minWidth: 44, maxWidth: .infinity, minHeight: 54)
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
        .presentationDetents(large ? [.large] : [.medium, .large])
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
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { openDetails() }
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
            HStack(spacing: 8) {
                ExpSymbol("drop.fill", size: 16)
                    .foregroundStyle(.blue)
                    .accessibilityHidden(true)
                Text(title)
                    .expFont(.subheadline, weight: .semibold)
                    .foregroundStyle(.blue)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if showsChevron {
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
                .fixedSize(horizontal: false, vertical: true)
            }
            DiaryProgressBar(fraction: snapshot.fraction, color: .blue)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
