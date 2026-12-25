import SwiftUI

/// Figure 1: crank, rod and piston only. Turning the crank moves the piston
/// up and down; the chart beside it plots how far down the bore it is, and a
/// key names the parts.
struct CrankSliderFigure: View {
    var onInteract: () -> Void = {}

    @State private var part: EnginePart?

    private typealias K = EngineKinematics

    var body: some View {
        EngineFigureCard(range: 360, initialAngle: 40, onInteract: onInteract) { angle, clock in
            GeometryReader { geo in
                let size = geo.size
                let mech = CGRect(x: 0, y: 16, width: size.width * 0.44, height: size.height - 16)
                let L = CylinderLayout(rect: mech, showHead: false)
                let chart = ChartFrame(
                    // Same height as the piston's own travel, so the two line up.
                    rect: CGRect(x: size.width * 0.56, y: L.p(0, K.pinHeightTDC + CylinderLayout.crownToPin).y,
                                 width: size.width * 0.42, height: L.len(K.stroke)),
                    x: 0...360, y: 0...1
                )

                ZStack(alignment: .topLeading) {
                    Canvas { ctx, _ in
                        let a = K.wrap360(angle)

                        // Hint ring around the crank.
                        let o = L.origin
                        let ring = L.len(CylinderLayout.crankcaseRadius) + 6
                        ctx.stroke(
                            Path(ellipseIn: CGRect(x: o.x - ring, y: o.y - ring, width: 2 * ring, height: 2 * ring)),
                            with: .color(Color.agPrimary.opacity(0.45)),
                            style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])
                        )

                        EngineArtwork.drawCylinder(ctx, L, angle: a)

                        // Chart: piston height against crank angle.
                        let f = chart
                        EngineDrawing.line(ctx, f.point(0, 0), f.point(360, 0), color: Color.theme.hairline)
                        EngineDrawing.line(ctx, f.point(0, 1), f.point(360, 1), color: Color.theme.hairline)
                        let curve = f.curve(from: 0, to: 360) { 1 - K.pistonTravel(angle: $0) }
                        ctx.stroke(curve, with: .color(Color.agPrimary.opacity(0.35)), lineWidth: 2)
                        let done = f.curve(from: 0, to: max(a, 0.5)) { 1 - K.pistonTravel(angle: $0) }
                        ctx.stroke(done, with: .color(Color.agPrimary), lineWidth: 2.5)
                        EngineDrawing.playhead(ctx, f, x: a)

                        let dot = f.point(a, 1 - K.pistonTravel(angle: a))
                        EngineDrawing.circle(ctx, at: dot, r: 5, fill: Color.agPrimary, stroke: nil)

                        // Tie the piston crown to its point on the chart.
                        let crown = L.p(-K.bore / 2, K.pinHeight(angle: a) + CylinderLayout.crownToPin)
                        EngineDrawing.line(ctx, crown, CGPoint(x: dot.x - 6, y: dot.y),
                                           color: Color.agPrimary, width: 1.5, dash: [2, 4])

                        EngineDrawing.label(ctx, "Highest point", at: CGPoint(x: f.rect.minX, y: f.rect.minY - 4), anchor: .bottomLeading)
                        EngineDrawing.label(ctx, "Lowest point", at: CGPoint(x: f.rect.minX, y: f.rect.maxY + 4), anchor: .topLeading)

                        let down = Int((K.pistonTravel(angle: a) * 100).rounded())
                        ctx.draw(Text("\(down)%").font(.quicksand(.bold, size: 26)).foregroundStyle(Color.agForeground),
                                 at: CGPoint(x: f.rect.minX, y: f.rect.maxY + 44), anchor: .topLeading)
                        EngineDrawing.label(ctx, "of the way down", at: CGPoint(x: f.rect.minX, y: f.rect.maxY + 78), anchor: .topLeading)
                    }

                    .contentShape(Rectangle())
                    .onTapGesture { point in
                        let hit = EngineArtwork.part(at: point, L, angle: angle)
                        select(hit.flatMap { EnginePart.basics.contains($0) ? $0 : nil })
                    }

                    if let part {
                        Canvas { ctx, size in
                            // Only the engine dims; the chart stays readable.
                            EngineArtwork.drawHighlight(part, ctx, L, size: CGSize(width: size.width * 0.46, height: size.height), angle: angle)
                        }
                        .allowsHitTesting(false)
                        .transition(.opacity)
                    }

                    CrankHandle(layout: L, clock: clock, onInteract: onInteract) { select(.crankshaft) }
                }
            }
            .frame(height: 292)
            .accessibilityElement()
            .accessibilityLabel("Crankshaft and piston")
            .accessibilityValue(
                "Crankshaft at \(Int(K.wrap360(angle))) degrees, piston \(Int((K.pistonTravel(angle: angle) * 100).rounded())) percent of the way down"
            )
        } footer: {
            PartsKey(parts: EnginePart.basics, whole: "engine", selection: $part, onInteract: onInteract) {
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
