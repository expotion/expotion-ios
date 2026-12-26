import SwiftUI
import WidgetKit

struct HomeRoutinePanel: View {
    let data: HomeData
    let tall: Bool
    let height: CGFloat
    let scale: CGFloat

    var body: some View {
        let row = (tall ? 32.0 : 26.0) * scale
        // WidgetKit can propose zero width or height during a size transition.
        // Leave room for at most the tasks and the add action.
        let slots = row > 0 ? (height - 20 * scale) / row : 0
        let capacity = slots.isFinite ? Int(min(Double(data.tasks.count + 1), max(0, slots))) : 0
        return VStack(alignment: .leading, spacing: 0) {
            Link(destination: NutritionShortcut.routine.url) {
                HStack {
                    Text(L("Действия:")).fontWeight(.semibold)
                    Spacer()
                    Text(L("%lld из %lld ›", data.tasks.filter(\.completed).count, data.tasks.count)).foregroundStyle(.secondary)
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
                    Label(L("Добавить рутину"), systemImage: "plus").foregroundStyle(.green)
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
}
