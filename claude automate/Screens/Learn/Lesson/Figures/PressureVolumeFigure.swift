import SwiftUI

/// Figure 4: cylinder pressure against volume. The loop is traced as the
/// engine turns; the area inside it is the work each cycle does.
struct PressureVolumeFigure: View {
    var onInteract: () -> Void = {}
    @State private var shadeWork = true

    private typealias K = EngineKinematics

    private static let peakPressure: Double = stride(from: 0.0, through: 720, by: 1)
        .map { EngineKinematics.pressure(angle: $0) }
        .max() ?? 1

    var body: some View {
        EngineFigureCard(initialAngle: 300, onInteract: onInteract) { angle, clock in
            VStack(alignment: .leading, spacing: AGSpacing.sm) {
                GeometryReader { geo in
                    let size = geo.size
                    let L = CylinderLayout(rect: CGRect(x: 0, y: 0, width: size.width * 0.36, height: size.height),
                                           showHead: true)
                    let f = ChartFrame(
                        rect: CGRect(x: size.width * 0.43, y: 24, width: size.width * 0.55, height: size.height - 50),
                        x: 0...(K.maxVolume * 1.04), y: 0...(Self.peakPressure * 1.08)
                    )
                    ZStack(alignment: .topLeading) {
                        Canvas { ctx, _ in
                            EngineArtwork.drawCylinder(ctx, L, angle: angle)

                            // Axes.
                            EngineDrawing.line(ctx, f.point(0, 0), f.point(f.x.upperBound, 0), color: Color.theme.borderStrong)
                            EngineDrawing.line(ctx, f.point(0, 0), f.point(0, f.y.upperBound), color: Color.theme.borderStrong)
                            EngineDrawing.label(ctx, "More space →", at: CGPoint(x: f.rect.maxX, y: f.rect.maxY + 6), anchor: .topTrailing)
                            EngineDrawing.label(ctx, "↑ Pressure", at: CGPoint(x: f.rect.minX - 4, y: f.rect.minY - 4), anchor: .bottomLeading)

                            // Work: compression and power strokes enclose the useful area.
                            if shadeWork {
                                var area = loop(f, from: 180, to: 540)
                                area.closeSubpath()
                                ctx.fill(area, with: .color(Color.theme.accent.opacity(0.28)))
                            }

                            ctx.stroke(loop(f, from: 0, to: 720), with: .color(Color.agPrimary.opacity(0.25)), lineWidth: 1.5)

                            let a = K.wrap720(angle)
                            if a > 0.5 {
                                ctx.stroke(loop(f, from: 0, to: a), with: .color(Color.agPrimary), lineWidth: 2.5)
                            }
                            let dot = f.point(K.volume(angle: a), K.pressure(angle: a))
                            EngineDrawing.circle(ctx, at: dot, r: 5, fill: Color.agPrimary, stroke: nil)

                            // The spark comes at the end of compression, just before the peak.
                            let spark = f.point(K.volume(angle: 360), K.pressure(angle: 360))
                            EngineDrawing.line(ctx, spark, CGPoint(x: spark.x + 46, y: spark.y),
                                               color: Color.theme.mutedText, dash: [2, 3])
                            EngineDrawing.circle(ctx, at: spark, r: 3.5, fill: Color.theme.accent, stroke: Color.theme.card)
                            EngineDrawing.label(ctx, "Spark", at: CGPoint(x: spark.x + 50, y: spark.y),
                                                anchor: .leading, color: Color.agForeground, weight: .semibold)
                            let peak = f.point(K.volume(angle: 372), K.pressure(angle: 372))
                            EngineDrawing.label(ctx, "Highest pressure", at: CGPoint(x: peak.x + 8, y: peak.y),
                                                anchor: .leading)
                        }
                        CrankHandle(layout: L, clock: clock, onInteract: onInteract)
                    }
                }
                .frame(height: 272)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Chart of pressure in the cylinder against the space the gas has")
                .accessibilityValue(
                    "\(EngineStroke(angle: angle).name) stroke, pressure about \(Int(K.pressure(angle: angle).rounded())) atmospheres"
                )

                Toggle(isOn: $shadeWork) {
                    Text("Shade the energy gained")
                        .font(.quicksand(.medium, size: 13))
                        .foregroundStyle(Color.agForeground)
                }
                .tint(Color.agPrimary)
                .onChange(of: shadeWork) { onInteract() }
            }
        }
    }

    private func loop(_ f: ChartFrame, from: Double, to: Double) -> Path {
        var path = Path()
        var a = from
        path.move(to: f.point(K.volume(angle: a), K.pressure(angle: a)))
        while a < to {
            a = min(to, a + 1)
            path.addLine(to: f.point(K.volume(angle: a), K.pressure(angle: a)))
        }
        return path
    }
}
