import SwiftUI

/// Figure 1: crank, rod and piston only. Turning the crank moves the piston
/// up and down; the chart beside it plots how far down the bore it is.
struct CrankSliderFigure: View {
    var onInteract: () -> Void = {}

    private typealias K = EngineKinematics

    var body: some View {
        EngineFigureCard(range: 360, initialAngle: 40, onInteract: onInteract) { angle, clock in
            GeometryReader { geo in
                let size = geo.size
                let mech = CGRect(x: 0, y: 4, width: size.width * 0.44, height: size.height - 8)
                let L = CylinderLayout(rect: mech, showHead: false)
                let chart = ChartFrame(
                    rect: CGRect(x: size.width * 0.56, y: 18, width: size.width * 0.42, height: size.height - 48),
                    x: 0...360, y: 0...1
                )

                ZStack(alignment: .topLeading) {
                    Canvas { ctx, _ in
                        let a = K.wrap360(angle)

                        // Hint ring around the crank.
                        let o = L.origin
                        let ring = L.crankHitRadius - 4
                        ctx.stroke(
                            Path(ellipseIn: CGRect(x: o.x - ring, y: o.y - ring, width: 2 * ring, height: 2 * ring)),
                            with: .color(Color.agPrimary.opacity(0.45)),
                            style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])
                        )

                        EngineDrawing.drawCylinder(ctx, L, angle: a)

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
                        let crown = L.p(K.bore / 2, K.pinHeight(angle: a) + CylinderLayout.crownToPin)
                        EngineDrawing.line(ctx, crown, CGPoint(x: f.rect.minX - 4, y: dot.y),
                                           color: Color.agPrimary.opacity(0.35), dash: [2, 3])

                        EngineDrawing.label(ctx, "Top", at: CGPoint(x: f.rect.minX, y: f.rect.minY - 4), anchor: .bottomLeading)
                        EngineDrawing.label(ctx, "Bottom", at: CGPoint(x: f.rect.minX, y: f.rect.maxY + 4), anchor: .topLeading)
                        EngineDrawing.label(ctx, "360°", at: CGPoint(x: f.rect.maxX, y: f.rect.maxY + 4), anchor: .topTrailing)
                    }

                    CrankHandle(layout: L, clock: clock, onInteract: onInteract)
                }
            }
            .frame(height: 240)
            .accessibilityElement()
            .accessibilityLabel("Crank and piston")
            .accessibilityValue(
                "Crank at \(Int(K.wrap360(angle))) degrees, piston \(Int(K.pistonTravel(angle: angle) * 100)) percent of the way down"
            )
        }
    }
}
