import SwiftUI

// The 2D figures in the "How brakes work" lesson. The parts themselves are drawn
// by `BrakeArtwork`.

// MARK: - Shared pieces

/// Re-draws a canvas every frame while `progress` animates, so a plain
/// `withAnimation` drives the whole diagram.
private struct ProgressCanvas: View, Animatable {
    var progress: Double
    let size: CGSize
    let draw: (GraphicsContext, Double) -> Void

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { ctx, canvas in
            var scaled = ctx
            let s = canvas.width / size.width
            scaled.scaleBy(x: s, y: s)
            draw(scaled, progress)
        }
        .aspectRatio(size.width / size.height, contentMode: .fit)
    }
}

/// A drawing whose parts light up when tapped.
private struct BrakeScene: View {
    let progress: Double
    let size: CGSize
    @Binding var part: BrakePart?
    let onInteract: () -> Void
    let draw: (GraphicsContext, Double) -> Void
    let drawPart: (BrakePart, GraphicsContext, Double) -> Void
    let partAt: (CGPoint, Double) -> BrakePart?

    @State private var width: CGFloat = 1

    var body: some View {
        ZStack {
            ProgressCanvas(progress: progress, size: size, draw: draw)
                .contentShape(Rectangle())
                .onTapGesture { point in
                    let s = size.width / width
                    let tapped = partAt(CGPoint(x: point.x * s, y: point.y * s), progress)
                    withAnimation(.easeOut(duration: 0.2)) { part = tapped == part ? nil : tapped }
                    onInteract()
                }
            if let part {
                ProgressCanvas(progress: progress, size: size) { ctx, p in
                    ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color.theme.card.opacity(0.76)))
                    drawPart(part, ctx, p)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max($0, 1) }
    }
}

private struct BrakeFigureCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: AGSpacing.md) { content }
            .padding(AGSpacing.cardPadding)
            .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Color.agCard))
            .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(Color.agBorder, lineWidth: 1))
    }
}

/// Released / Pressed, animating the drawing between the two.
private struct PedalSwitch: View {
    @Binding var pressed: Bool
    let duration: Double
    let onInteract: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        EnginePillSwitch(options: [(false, "Pedal released"), (true, "Pedal pressed")], selection: Binding(
            get: { pressed },
            set: { value in
                guard value != pressed else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: duration)) { pressed = value }
                onInteract()
            }
        ))
    }
}

// MARK: - 1. The brake system

/// Pedal → booster → master cylinder → brake line → caliper. Press the pedal and
/// the pressure runs down the line until the pads clamp the disc.
struct BrakeSystemFigure: View {
    var onInteract: () -> Void = {}
    @State private var pressed = false
    @State private var part: BrakePart?

    var body: some View {
        BrakeFigureCard {
            BrakeScene(progress: pressed ? 1 : 0, size: BrakeArtwork.System.size, part: $part, onInteract: onInteract) { ctx, p in
                BrakeArtwork.System(p).draw(ctx)
            } drawPart: { part, ctx, p in
                BrakeArtwork.System(p).draw(part, ctx)
            } partAt: { point, p in
                BrakeArtwork.System(p).part(at: point)
            }
            .accessibilityElement()
            .accessibilityLabel("Brake system from pedal to disc")
            .accessibilityValue(pressed
                ? "Pedal pressed. Pressure travels down the brake line and the pads squeeze the disc."
                : "Pedal released. The pads sit just clear of the disc.")

            PedalSwitch(pressed: $pressed, duration: 1.8, onInteract: onInteract)

            PartsKey(parts: BrakeArtwork.System.parts, whole: "drawing", selection: $part, onInteract: onInteract) {
                BrakePartPicture(part: $0)
            }
        }
    }
}

// MARK: - 2. Why fluid makes you stronger

/// The pedal pushes a narrow piston; the same fluid pushes a wide one at the
/// wheel. Drag the slider and read how much stronger the push comes out.
struct HydraulicLeverageFigure: View {
    var onInteract: () -> Void = {}
    /// Starts part-way down so the difference shows before anyone touches it.
    @State private var press: Double = 0.5

    /// The wide piston is three times as wide, so it has nine times the surface.
    private static let gain = 9
    private static let size = CGSize(width: 330, height: 228)

    /// The first part of the press only closes the gap; force builds after that.
    private static func pressure(_ p: Double) -> Double { max(0, (p - 0.15) / 0.85) }
    private var pushIn: Int { Int((Self.pressure(press) * 60).rounded()) }

    var body: some View {
        BrakeFigureCard {
            HStack(alignment: .center) {
                readout("At the pedal", pushIn, color: Color.agForeground, alignment: .leading)
                Spacer()
                HStack(spacing: 5) {
                    Text("\(Self.gain)× stronger")
                    Image(systemName: "arrow.right")
                }
                .font(.quicksand(.bold, size: 13))
                .foregroundStyle(Color.agPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(Color.agPrimary10))
                Spacer()
                readout("At the wheel", pushIn * Self.gain, color: Color.agTerracotta, alignment: .trailing)
            }
            .accessibilityHidden(true)

            ProgressCanvas(progress: press, size: Self.size) { ctx, p in Self.draw(ctx, p) }
                .accessibilityElement()
                .accessibilityLabel("The pedal pushes a narrow piston. Fluid carries the push to a wide piston at the wheel.")
                .accessibilityValue("\(pushIn) pounds at the pedal, \(pushIn * Self.gain) pounds at the wheel")

            HStack(spacing: AGSpacing.md) {
                Text("Press the pedal")
                    .font(.quicksand(.medium, size: 15))
                    .foregroundStyle(Color.agForeground)
                Slider(value: Binding(get: { press }, set: { press = $0; onInteract() }), in: 0...1)
                    .tint(Color.agPrimary)
                    .accessibilityLabel("Press the pedal")
            }
        }
    }

    private func readout(_ title: String, _ pounds: Int, color: Color, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(title)
                .font(.quicksand(.medium, size: 13))
                .foregroundStyle(Color.agMutedForeground)
            Text("\(pounds) lb")
                .font(.quicksand(.bold, size: 24))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(width: 92, alignment: alignment == .leading ? .leading : .trailing)
    }

    private static func draw(_ ctx: GraphicsContext, _ p: Double) {
        let ink = BrakeArtwork.inks
        let axis: CGFloat = 64
        let force = pressure(p)
        let clamp = min(1, p / 0.15)

        // The narrow piston travels nine times as far as the wide one.
        let travel = 26 * min(1, p / 0.15) + 8 * force
        let rodDrop: CGFloat = 58
        let pedal = BrakeArtwork.Pedal(pivot: CGPoint(x: 70, y: 6), rodDrop: rodDrop, padDrop: 104,
                                       swing: atan((travel - 17) / rodDrop))
        let caliper = BrakeArtwork.Caliper(origin: CGPoint(x: 288, y: axis), gap: 2, clamp: clamp, pressure: force,
                                           discDrop: 72, inlet: .side)

        var pipe = Path()
        pipe.move(to: CGPoint(x: 169, y: axis))
        pipe.addLine(to: caliper.port)
        BrakeArtwork.drawLine(ctx, pipe, filled: 0)
        ctx.stroke(pipe, with: .color(ink.fluid(force)), lineWidth: 3.6)

        let pistonX = pedal.rodX + 50
        BrakeArtwork.drawCylinder(ctx, x0: 100, x1: 170, y: axis, bore: 9, wall: 4, outlet: 1.8,
                                  pistonX: pistonX, pistonLength: 11, pressure: force)
        BrakeArtwork.drawPushrod(ctx, from: pedal.rodX, to: pistonX, y: axis)
        BrakeArtwork.drawPedal(ctx, pedal)
        BrakeArtwork.drawShoe(ctx, on: pedal)
        BrakeArtwork.drawCaliper(ctx, caliper)

        // Each piston seen head-on, with the fluid's equal pushes spread over it.
        let faceY: CGFloat = 162
        let narrow = CGPoint(x: 136, y: faceY), wide = CGPoint(x: 236, y: faceY)
        for (centre, top) in [(narrow, axis + 17), (wide, axis + 44)] {
            let r: CGFloat = centre == narrow ? 9 : 27
            EngineDrawing.line(ctx, CGPoint(x: centre.x, y: top), CGPoint(x: centre.x, y: faceY - r - 3),
                               color: ink.castEdge, dash: [2, 3])
            let face = Path(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r))
            ctx.fill(face, with: .color(ink.light))
            ctx.stroke(face, with: .color(ink.line), lineWidth: 1)
        }
        let ring = (0..<8).map { i in
            let a = Double(i) * .pi / 4
            return CGPoint(x: wide.x + 17.5 * cos(a), y: wide.y + 17.5 * sin(a))
        }
        for dot in [narrow, wide] + ring {
            let r: CGFloat = 4.2
            ctx.fill(Path(ellipseIn: CGRect(x: dot.x - r, y: dot.y - r, width: 2 * r, height: 2 * r)),
                     with: .color(ink.fluid(force)))
        }
        EngineDrawing.label(ctx, "Narrow piston", at: CGPoint(x: narrow.x, y: 204))
        EngineDrawing.label(ctx, "Wide piston", at: CGPoint(x: wide.x, y: 204))
        EngineDrawing.label(ctx, "1 push", at: CGPoint(x: narrow.x, y: 218), color: Color.theme.ink, weight: .bold)
        EngineDrawing.label(ctx, "9 pushes", at: CGPoint(x: wide.x, y: 218), color: Color.theme.ink, weight: .bold)
    }
}

// MARK: - 3. Caliper, released and pressed

/// A caliper cut open. Press the pedal and the piston pushes out, closing the
/// hair's gap so both pads grip the disc.
struct CaliperClampFigure: View {
    var onInteract: () -> Void = {}
    @State private var pressed = false
    @State private var part: BrakePart?

    private static let size = CGSize(width: 330, height: 226)

    private static func caliper(_ p: Double) -> BrakeArtwork.Caliper {
        BrakeArtwork.Caliper(origin: CGPoint(x: 200, y: 122), scale: 1.62, gap: 4, clamp: BrakeArtwork.smooth(p / 0.7),
                             pressure: BrakeArtwork.smooth((p - 0.45) / 0.55), discDrop: 64)
    }

    private static func drawHose(_ ctx: GraphicsContext, _ p: Double) {
        let port = caliper(p).port
        var hose = Path()
        hose.move(to: CGPoint(x: port.x, y: 0))
        hose.addLine(to: CGPoint(x: port.x, y: port.y + 1))
        BrakeArtwork.drawLine(ctx, hose, width: 11, filled: 0)
        ctx.stroke(hose, with: .color(BrakeArtwork.inks.fluid(caliper(p).pressure)), lineWidth: 6.5)
    }

    var body: some View {
        BrakeFigureCard {
            BrakeScene(progress: pressed ? 1 : 0, size: Self.size, part: $part, onInteract: onInteract) { ctx, p in
                Self.drawHose(ctx, p)
                BrakeArtwork.drawCaliper(ctx, Self.caliper(p))
            } drawPart: { part, ctx, p in
                BrakeArtwork.drawCaliper(ctx, Self.caliper(p), only: part)
            } partAt: { point, p in
                [.piston, .pads, .disc, .caliper].first { Self.caliper(p).bounds($0).contains(point) }
            }
            .accessibilityElement()
            .accessibilityLabel("Caliper cut open, showing the piston, pads and disc")
            .accessibilityValue(pressed
                ? "Pressed: the piston pushes out and both pads grip the disc."
                : "Released: a small gap between each pad and the disc.")

            PedalSwitch(pressed: $pressed, duration: 0.9, onInteract: onInteract)

            PartsKey(parts: [BrakePart.caliper, .piston, .pads, .disc], whole: "drawing", selection: $part, onInteract: onInteract) {
                BrakePartPicture(part: $0)
            }
        }
    }
}

#Preview {
    ScrollView {
        VStack(spacing: 20) {
            BrakeSystemFigure()
            HydraulicLeverageFigure()
            CaliperClampFigure()
        }
        .padding()
    }
}
