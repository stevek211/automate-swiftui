import SwiftUI

/// The engine from "How an engine works" with its oil system: fresh oil, old
/// oil, and what the shop does in an oil change.
struct OilChangeFigure: View {
    var onInteract: () -> Void = {}
    @State private var view: OilView = .fresh

    private enum OilView: Hashable {
        case fresh, old, change

        var title: String {
            switch self {
            case .fresh: "A thin layer protects the engine"
            case .old: "Full doesn’t mean fresh"
            case .change: "What the shop does"
            }
        }

        var detail: String {
            switch self {
            case .fresh: "Oil keeps moving metal parts from rubbing directly against each other. That helps them last longer."
            case .old: "Even if the level stays full, oil loses its ability to protect the engine. Waiting too long can wear parts down faster."
            case .change: "The shop drains the used oil, replaces the oil filter when due and adds fresh oil. Then it checks the level."
            }
        }
    }

    private static let restingAngle = 40.0
    /// Two turns of the cycle, which gives the whole job about ten seconds at 1×.
    private static let changeRange = 1440.0

    private var changeProgress: ((Double) -> String)? {
        guard view == .change else { return nil }
        return { angle in
            let step = OilChangeStep(progress: Self.progress(angle))
            return "Step \(step.rawValue + 1) of \(OilChangeStep.allCases.count)"
        }
    }

    var body: some View {
        EngineFigureCard(range: view == .change ? Self.changeRange : 360, initialAngle: Self.restingAngle,
                         progress: changeProgress, onInteract: onInteract) { angle, clock in
            VStack(alignment: .leading, spacing: AGSpacing.md) {
                EnginePillSwitch(options: [(.fresh, "Fresh oil"), (.old, "Old oil"), (.change, "Oil change")],
                                 selection: selection(clock))
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Oil shown")

                drawing(angle: angle, clock: clock)
                    .frame(height: 300)

                VStack(alignment: .leading, spacing: 4) {
                    Text(view.title)
                        .font(.quicksandScaled(.semibold, size: 16))
                        .foregroundStyle(Color.agForeground)
                    Text(view.detail)
                        .font(.quicksandScaled(.regular, size: 14))
                        .foregroundStyle(Color.agMutedForeground)
                        .lineSpacing(2)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func drawing(angle: Double, clock: EngineClock) -> some View {
        GeometryReader { geo in
            let f = OilArtwork.frame(in: geo.size)
            let progress = Self.progress(angle)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    if view == .change {
                        OilArtwork.drawChange(ctx, f, progress: progress)
                    } else {
                        OilArtwork.drawRunning(ctx, f, angle: angle, isOld: view == .old)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityLabel)
                .accessibilityValue(view == .change ? OilChangeStep(progress: progress).title : "")

                if view == .change {
                    let left = f.p(88, 0).x
                    steps(current: OilChangeStep(progress: progress))
                        .frame(width: geo.size.width - left)
                        .offset(x: left, y: f.p(0, 230).y)
                        .accessibilityHidden(true)
                } else {
                    CrankHandle(layout: CylinderLayout(frame: f), clock: clock, onInteract: onInteract)
                }
            }
        }
    }

    private func steps(current: OilChangeStep) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(OilChangeStep.allCases, id: \.rawValue) { step in
                let active = step == current
                Text("\(step.rawValue + 1). \(step.title)")
                    .font(.quicksand(active ? .bold : .medium, size: 12))
                    .foregroundStyle(active ? Color.agForeground : Color.agMutedForeground)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(active ? Color.agPrimary10 : Color.clear)
                    )
            }
        }
    }

    /// The oil change always starts from the beginning and plays itself. Going back to
    /// the running engine stops it where the drawing is easiest to read.
    private func selection(_ clock: EngineClock) -> Binding<OilView> {
        Binding(get: { view }, set: { new in
            guard new != view else { return }
            if new == .change {
                clock.set(0)
                clock.play()
            } else if view == .change {
                clock.pause()
                clock.set(Self.restingAngle)
            }
            view = new
            onInteract()
        })
    }

    private static func progress(_ angle: Double) -> Double {
        let r = angle.truncatingRemainder(dividingBy: changeRange) / changeRange
        return r < 0 ? r + 1 : r
    }

    private var accessibilityLabel: String {
        switch view {
        case .fresh: "Engine cutaway. Clean oil is pumped from the pan through the filter to the moving parts, then drips back."
        case .old: "Engine cutaway. Dark oil with specks of dirt goes around the engine."
        case .change: "Engine cutaway during an oil change"
        }
    }
}
