import SwiftUI

/// Figure 2: the whole cylinder, with valves, spark plug and coloured gas,
/// a list of the four strokes with the current one highlighted, and a key that
/// names every part.
struct CylinderCutawayFigure: View {
    var onInteract: () -> Void = {}
    @State private var part: EnginePart?

    var body: some View {
        EngineFigureCard(initialAngle: 60, onInteract: onInteract) { angle, clock in
            let current = EngineStroke(angle: angle)
            HStack(alignment: .center, spacing: AGSpacing.sm) {
                GeometryReader { geo in
                    let L = CylinderLayout(rect: CGRect(origin: .zero, size: geo.size), showHead: true)
                    ZStack(alignment: .topLeading) {
                        Canvas { ctx, _ in
                            EngineArtwork.drawCylinder(ctx, L, angle: angle)
                            EngineArtwork.drawPortLabels(ctx, L, angle: angle, width: geo.size.width)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { point in
                            select(EngineArtwork.part(at: point, L, angle: angle))
                        }

                        if let part {
                            Canvas { ctx, size in
                                EngineArtwork.drawHighlight(part, ctx, L, size: size, angle: angle)
                            }
                            .allowsHitTesting(false)
                            .transition(.opacity)
                        }

                        CrankHandle(layout: L, clock: clock, onInteract: onInteract) { select(.crankshaft) }
                    }
                }
                .frame(width: 181)

                VStack(alignment: .leading, spacing: AGSpacing.sm) {
                    ForEach(EngineStroke.allCases, id: \.rawValue) { stroke in
                        let active = stroke == current
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(stroke.rawValue + 1). \(stroke.name)")
                                .font(.quicksand(active ? .bold : .medium, size: 14))
                                .foregroundStyle(active ? Color.agForeground : Color.agMutedForeground)
                            if active {
                                Text(stroke.summary)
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
            .frame(height: 316)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Engine cylinder cutaway")
            .accessibilityValue("\(current.name) stroke: \(current.summary)")
        } footer: {
            PartsKey(parts: EnginePart.allCases, whole: "engine", selection: $part, onInteract: onInteract) {
                EnginePartPicture(part: $0)
            }
        }
    }

    /// Lights up a part, or clears it if it's already lit or nothing was hit.
    private func select(_ tapped: EnginePart?) {
        withAnimation(.easeOut(duration: 0.2)) { part = tapped == part ? nil : tapped }
        onInteract()
    }
}
