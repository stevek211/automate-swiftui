import SwiftUI

/// Figure 2: the whole cylinder, with valves, spark plug and coloured gas,
/// and a list of the four strokes with the current one highlighted.
struct CylinderCutawayFigure: View {
    var onInteract: () -> Void = {}

    var body: some View {
        EngineFigureCard(onInteract: onInteract) { angle, clock in
            let current = EngineStroke(angle: angle)
            HStack(alignment: .center, spacing: AGSpacing.md) {
                GeometryReader { geo in
                    let L = CylinderLayout(rect: CGRect(origin: .zero, size: geo.size), showHead: true)
                    ZStack(alignment: .topLeading) {
                        Canvas { ctx, _ in
                            EngineDrawing.drawCylinder(ctx, L, angle: angle)
                        }
                        CrankHandle(layout: L, clock: clock, onInteract: onInteract)
                    }
                }
                .frame(width: 170)

                VStack(alignment: .leading, spacing: AGSpacing.sm) {
                    ForEach(EngineStroke.allCases, id: \.rawValue) { stroke in
                        let active = stroke == current
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(stroke.rawValue + 1). \(stroke.name)")
                                .font(.quicksand(active ? .bold : .medium, size: 14))
                                .foregroundStyle(active ? Color.agForeground : Color.agMutedForeground)
                            if active {
                                Text(stroke.summary.prefix(1).capitalized + stroke.summary.dropFirst())
                                    .font(.quicksand(.regular, size: 12))
                                    .foregroundStyle(Color.agMutedForeground)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(active ? Color.agPrimary10 : Color.clear)
                        )
                    }
                }
                .animation(.snappy(duration: 0.2), value: current)
            }
            .frame(height: 280)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Engine cylinder cutaway")
            .accessibilityValue("\(current.name) stroke: \(current.summary)")
        }
    }
}
