import SwiftUI
import UIKit
import ExpotionDesign

struct GoalPaceView: View {
    let pace: GoalEstimate.Pace
    let planOnly: Bool
    @Binding var tracking: Bool
    let change: (Double) -> Void
    private let colors: [Color] = [.secondary, ExpCalcStyle.green, .orange, Color(red: 1, green: 0.35, blue: 0.13), .red]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(planOnly ? L("Плановый темп") : pace.title)
                    .foregroundStyle(planOnly || pace.band == 0 ? Color.primary : colors[pace.band])
                Spacer()
                Text((planOnly || pace.weekly == 0 ? "" : "≈ ") + (pace.weekly > 0 ? "+" : "") + GoalsEditorModel.text(pace.weekly) + L(" кг/нед."))
            }.expFont(.subheadline, weight: .semibold).minimumScaleFactor(0.8)
            HStack {
                Text(planOnly ? L("Темп не меняет норму калорий") : pace.note)
                Spacer()
                Text(L("%@%% веса", GoalsEditorModel.text(pace.percent)))
            }.expFont(.caption).foregroundStyle(.secondary)
            PaceSlider(position: pace.sliderValue, tracking: $tracking, change: change)
                .onDisappear { tracking = false }
                .frame(height: 44)
                .background {
                    GeometryReader { geo in
                        let stops = GoalEstimate.Pace.stops
                        let edges = stops.reversed().map { 0.5 - $0 } + stops.map { 0.5 + $0 }
                        HStack(spacing: 0) {
                            ForEach(0..<9, id: \.self) { i in
                                colors[abs(4 - i)].frame(width: geo.size.width * (edges[i+1] - edges[i]))
                            }
                        }
                    }
                    .frame(height: 7).clipShape(Capsule()).padding(.horizontal, 15)
                }
            HStack {
                Text(L("Похудение"))
                Spacer()
                Text(L("Набор"))
            }.expFont(.caption).foregroundStyle(.secondary)
        }.padding(.vertical, 10)
    }
}

// Keep the system thumb and interaction above the full, uninterrupted track.
private struct PaceSlider: UIViewRepresentable {
    let position: Double
    @Binding var tracking: Bool
    let change: (Double) -> Void

    @MainActor final class Coordinator: NSObject {
        var parent: PaceSlider
        init(_ parent: PaceSlider) { self.parent = parent }

        @objc func began() { parent.tracking = true }
        @objc func ended() { parent.tracking = false }

        @objc func moved(_ slider: UISlider) {
            let value = Double(slider.value)
            if abs(value - 0.5) <= GoalEstimate.Pace.stops[0] { slider.value = 0.5 }
            parent.change(Double(slider.value))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UISlider {
        let slider = UISlider()
        slider.minimumTrackTintColor = .clear
        slider.maximumTrackTintColor = .clear
        slider.accessibilityLabel = L("Темп изменения веса")
        slider.accessibilityIdentifier = "goals.speed"
        slider.addTarget(context.coordinator, action: #selector(Coordinator.began), for: .touchDown)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.ended),
                         for: [.touchUpInside, .touchUpOutside, .touchCancel])
        slider.addTarget(context.coordinator, action: #selector(Coordinator.moved(_:)), for: .valueChanged)
        return slider
    }

    func updateUIView(_ slider: UISlider, context: Context) {
        context.coordinator.parent = self
        if !slider.isTracking { slider.value = Float(position) }
    }
}
