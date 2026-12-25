import SwiftUI

/// Figure 3: how far each valve is open across the whole cycle, next to the
/// cylinder, with an optional highlight on valve overlap.
struct ValveTimingFigure: View {
    var onInteract: () -> Void = {}
    @State private var showOverlap = false

    private typealias K = EngineKinematics

    var body: some View {
        EngineFigureCard(initialAngle: 90, onInteract: onInteract) { angle, clock in
            VStack(alignment: .leading, spacing: AGSpacing.sm) {
                GeometryReader { geo in
                    let size = geo.size
                    let L = CylinderLayout(rect: CGRect(x: 0, y: 0, width: size.width * 0.36, height: size.height),
                                           showHead: true)
                    let f = ChartFrame(
                        rect: CGRect(x: size.width * 0.41, y: 22, width: size.width * 0.58, height: size.height - 48),
                        x: 0...720, y: 0...K.maxValveLift
                    )
                    ZStack(alignment: .topLeading) {
                        Canvas { ctx, _ in
                            EngineArtwork.drawCylinder(ctx, L, angle: angle)

                            EngineDrawing.strokeBands(ctx, f, short: true)
                            if showOverlap {
                                for (from, to) in [(0.0, K.exhaustClose - 720), (720 + K.intakeOpen, 720.0)] {
                                    let r = CGRect(x: f.point(from, 0).x, y: f.rect.minY,
                                                   width: f.point(to, 0).x - f.point(from, 0).x, height: f.rect.height)
                                    ctx.fill(Path(r), with: .color(Color.theme.accent.opacity(0.35)))
                                }
                            }
                            EngineDrawing.line(ctx, f.point(0, 0), f.point(720, 0), color: Color.theme.borderStrong)

                            // Each curve is drawn only while its valve is open, so
                            // neither hides the other along the closed line.
                            func hump(_ from: Double, _ to: Double, _ color: Color, _ lift: @escaping (Double) -> Double) {
                                ctx.stroke(f.curve(from: from, to: to, lift), with: .color(color),
                                           style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            }
                            hump(0, K.intakeClose, EngineDrawing.intakeColor) { K.intakeLift(angle: $0) }
                            hump(720 + K.intakeOpen, 720, EngineDrawing.intakeColor) { K.intakeLift(angle: $0) }
                            hump(K.exhaustOpen, 720, EngineDrawing.exhaustColor) { K.exhaustLift(angle: $0) }
                            hump(0, K.exhaustClose - 720, EngineDrawing.exhaustColor) { K.exhaustLift(angle: $0) }

                            let a = K.wrap720(angle)
                            EngineDrawing.playhead(ctx, f, x: a)
                            let inLift = K.intakeLift(angle: a), outLift = K.exhaustLift(angle: a)
                            if inLift == 0, outLift == 0 {
                                // Both shut: one hollow dot on the closed line.
                                EngineDrawing.circle(ctx, at: f.point(a, 0), r: 4, fill: Color.theme.card,
                                                     stroke: Color.theme.mutedText)
                            }
                            if inLift > 0 {
                                EngineDrawing.circle(ctx, at: f.point(a, inLift), r: 4.5,
                                                     fill: EngineDrawing.intakeColor, stroke: nil)
                            }
                            if outLift > 0 {
                                EngineDrawing.circle(ctx, at: f.point(a, outLift), r: 4.5,
                                                     fill: EngineDrawing.exhaustColor, stroke: nil)
                            }

                            EngineDrawing.label(ctx, "● Intake valve", at: CGPoint(x: f.rect.minX, y: 2),
                                                anchor: .topLeading, color: EngineDrawing.intakeColor, weight: .semibold)
                            EngineDrawing.label(ctx, "● Exhaust valve", at: CGPoint(x: f.rect.maxX, y: 2),
                                                anchor: .topTrailing, color: EngineDrawing.exhaustColor, weight: .semibold)
                        }
                        CrankHandle(layout: L, clock: clock, onInteract: onInteract)
                    }
                }
                .frame(height: 272)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Valve timing chart")
                .accessibilityValue(valveState(angle))

                Toggle(isOn: $showOverlap) {
                    Text("Show when both valves are open")
                        .font(.quicksand(.medium, size: 13))
                        .foregroundStyle(Color.agForeground)
                }
                .tint(Color.agPrimary)
                .onChange(of: showOverlap) { onInteract() }
            }
        }
    }

    private func valveState(_ angle: Double) -> String {
        let i = K.intakeLift(angle: angle) > 0.05
        let e = K.exhaustLift(angle: angle) > 0.05
        switch (i, e) {
        case (true, true): return "Both valves open"
        case (true, false): return "Intake valve open"
        case (false, true): return "Exhaust valve open"
        case (false, false): return "Both valves closed"
        }
    }
}
