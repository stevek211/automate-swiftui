import SwiftUI

/// Figure 5: an inline four firing 1-3-4-2, and the torque it sends to the
/// crankshaft compared with a single cylinder on its own.
struct MultiCylinderFigure: View {
    var onInteract: () -> Void = {}
    @State private var showAllFour = true

    private typealias K = EngineKinematics

    private static let torqueRange: ClosedRange<Double> = {
        let samples = stride(from: 0.0, through: 720, by: 1).flatMap {
            [EngineKinematics.torque(angle: $0), EngineKinematics.totalTorque(angle: $0)]
        }
        return (samples.min() ?? -1)...(samples.max() ?? 1)
    }()

    var body: some View {
        EngineFigureCard(initialAngle: 0, onInteract: onInteract) { angle, _ in
            VStack(alignment: .leading, spacing: AGSpacing.md) {
                Canvas { ctx, size in
                    let w = size.width / 4
                    for cylinder in 1...4 {
                        let local = angle - K.phaseOffset(cylinder: cylinder)
                        let rect = CGRect(x: w * Double(cylinder - 1), y: 18, width: w, height: size.height - 36)
                        let L = CylinderLayout(rect: rect.insetBy(dx: 3, dy: 0), showHead: true)
                        EngineDrawing.drawCylinder(ctx, L, angle: local)

                        let stroke = EngineStroke(angle: local)
                        let firing = stroke == .power
                        EngineDrawing.label(ctx, "\(cylinder)", at: CGPoint(x: rect.midX, y: 0), anchor: .top,
                                            color: Color.agForeground, weight: .bold)
                        EngineDrawing.label(ctx, stroke.name, at: CGPoint(x: rect.midX, y: size.height), anchor: .bottom,
                                            color: firing ? Color.theme.secondary : Color.theme.mutedText,
                                            weight: firing ? .bold : .medium)
                    }
                }
                .frame(height: 180)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Four cylinders firing in the order 1, 3, 4, 2")
                .accessibilityValue(firingState(angle))

                Canvas { ctx, size in
                    let f = ChartFrame(rect: CGRect(x: 0, y: 18, width: size.width, height: size.height - 40),
                                       x: 0...720, y: Self.torqueRange)
                    EngineDrawing.strokeBands(ctx, f, labelled: false)
                    EngineDrawing.line(ctx, f.point(0, 0), f.point(720, 0), color: Color.theme.borderStrong)

                    let allFour = showAllFour
                    let torque: (Double) -> Double = { a in
                        allFour ? K.totalTorque(angle: a) : K.torque(angle: a)
                    }
                    let color = showAllFour ? Color.agPrimary : EngineDrawing.exhaustColor
                    ctx.stroke(f.curve(from: 0, to: 720, step: 1, torque), with: .color(color), lineWidth: 2.5)

                    let a = K.wrap720(angle)
                    EngineDrawing.playhead(ctx, f, x: a)
                    EngineDrawing.circle(ctx, at: f.point(a, torque(a)), r: 4.5, fill: color, stroke: nil)

                    EngineDrawing.label(ctx, "Twisting force on the crankshaft", at: CGPoint(x: 0, y: 0),
                                        anchor: .topLeading, color: Color.agForeground, weight: .semibold)
                    EngineDrawing.label(ctx, "Above the line pushes the crank, below holds it back",
                                        at: CGPoint(x: size.width / 2, y: size.height), anchor: .bottom)
                }
                .frame(height: 140)
                .accessibilityHidden(true)

                Picker("Cylinders shown", selection: $showAllFour) {
                    Text("All four cylinders").tag(true)
                    Text("Cylinder 1 alone").tag(false)
                }
                .pickerStyle(.segmented)
                .onChange(of: showAllFour) { onInteract() }
            }
        }
    }

    private func firingState(_ angle: Double) -> String {
        let firing = (1...4).first { EngineStroke(angle: angle - K.phaseOffset(cylinder: $0)) == .power } ?? 1
        return "Cylinder \(firing) is on its power stroke"
    }
}
