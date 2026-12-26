import Foundation
import Observation

@MainActor @Observable
final class WeightEditorModel {
    let editing: Weight?
    var date: Date
    var time: Date
    private var drafts: [String: String] = [:]
    private var existing: [Weight] = []
    private(set) var saving = false
    private(set) var issue: String?

    init(day: Date, editing: Weight? = nil, now: Date = .now) {
        self.editing = editing
        date = min(day, now)
        time = now
    }

    private var key: String { editing?.date ?? DiaryDay.key(date) }

    private func measurementTime(expert: Bool) -> String? {
        if let editing { return editing.time }
        guard expert else { return nil }
        let components = Calendar.current.dateComponents([.hour, .minute], from: time)
        return String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
    }

    func record(expert: Bool) -> Weight? {
        if let editing { return editing }
        let selectedTime = measurementTime(expert: expert)
        let day = key
        return existing.first { $0.date == day && $0.time == selectedTime }
    }

    func kilograms(expert: Bool) -> String {
        drafts[key] ?? record(expert: expert).map { $0.kg.formatted(.number.grouping(.never)) } ?? ""
    }

    func update(_ text: String) { drafts[key] = text }

    private func amount(expert: Bool) -> Double? {
        guard let value = DiaryDay.number(kilograms(expert: expert)), value > 0 else { return nil }
        return value
    }

    func canSave(expert: Bool) -> Bool { !saving && amount(expert: expert) != nil }

    func load(from reader: any WeightReading, expert: Bool) async {
        guard editing == nil, let values = try? await reader.weights(timed: expert),
              !Task.isCancelled else { return }
        existing = values
    }

    func save(to writer: any WeightWriting, expert: Bool) async -> Weight? {
        guard !saving, let value = amount(expert: expert) else { return nil }
        let timestamp = measurementTime(expert: expert)
        saving = true
        issue = nil
        defer { saving = false }
        do {
            return try await writer.saveWeight(kg: value, date: key, time: timestamp)
        } catch APIError.failed(status: 405, message: _) where timestamp != nil {
            issue = L("Сервер пока не поддерживает замеры с указанием времени. Запись не сохранена.")
        } catch {
            issue = ConnectionRegion.inlineMessage(for: error)
        }
        return nil
    }
}
