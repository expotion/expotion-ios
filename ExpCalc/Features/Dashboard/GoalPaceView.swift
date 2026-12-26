import SwiftUI
import UIKit
import ExpotionDesign

struct GoalPaceView: View {
    @Environment(\.expUsesLargeLayout) private var large
    let pace: GoalEstimate.Pace
    let planOnly: Bool
    @Binding var tracking: Bool
    let change: (Double) -> Void
    private let colors: [Color] = [.secondary, ExpCalcStyle.green, .orange, Color(red: 1, green: 0.35, blue: 0.13), .red]

    private var title: String { planOnly ? L("Плановый темп") : pace.title }
    private var note: String { planOnly ? L("Темп не меняет норму калорий") : pace.note }
    private var rate: String {
        (planOnly || pace.weekly == 0 ? "" : "≈ ") + (pace.weekly > 0 ? "+" : "")
            + GoalsEditorModel.text(pace.weekly) + L(" кг/нед.")
    }
    private var percent: String { L("%@%% веса", GoalsEditorModel.text(pace.percent)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if large {
                // Changing the number of lines in the feedback must not move the thumb under the finger.
                slider
                directions
                VStack(alignment: .leading, spacing: 5) {
                    Text(rate).expFont(.body, weight: .semibold)
                    Text(percent).expFont(.caption).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if !planOnly {
                            Circle().fill(colors[pace.band]).frame(width: 11, height: 11)
                        }
                        Text(title).expFont(.subheadline, weight: .semibold)
                    }
                    if !note.isEmpty { Text(note).expFont(.caption).foregroundStyle(.secondary) }
                }
                .padding(.top, 8)
                .accessibilityElement(children: .combine)
            } else {
                HStack {
                    Text(title).foregroundStyle(planOnly || pace.band == 0 ? Color.primary : colors[pace.band])
                    Spacer(minLength: 4)
                    Text(rate).multilineTextAlignment(.trailing)
                }.expFont(.subheadline, weight: .semibold)
                HStack {
                    Text(note)
                    Spacer(minLength: 4)
                    Text(percent).multilineTextAlignment(.trailing)
                }.expFont(.caption).foregroundStyle(.secondary)
                slider
                directions
            }
        }.padding(.vertical, 10)
    }

    private var directions: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(L("Похудение")).fixedSize()
                Spacer()
                Text(L("Набор")).fixedSize()
            }
            VStack(spacing: 4) {
                Label(L("Похудение"), fixedSymbol: "arrow.left", size: 18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Text(L("Набор"))
                    ExpSymbol("arrow.right", size: 18)
                }.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .expFont(.caption)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private var slider: some View {
        PaceSlider(position: pace.sliderValue, spokenValue: [title, rate, percent].joined(separator: ", "),
                   tracking: $tracking, change: change)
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
                .accessibilityHidden(true)
            }
    }
}

// Keep the system thumb and interaction above the full, uninterrupted track.
private struct PaceSlider: UIViewRepresentable {
    let position: Double
    let spokenValue: String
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
        slider.accessibilityValue = spokenValue
    }
}
