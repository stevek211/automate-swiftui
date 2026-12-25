import SwiftUI

// MARK: - Brake parts

enum BrakePart: LessonPart {
    case pedal, booster, masterCylinder, reservoir, line, caliper, piston, pads, disc

    var title: String {
        switch self {
        case .pedal: "Pedal"
        case .booster: "Brake booster"
        case .masterCylinder: "Master cylinder"
        case .reservoir: "Fluid reservoir"
        case .line: "Brake line"
        case .caliper: "Caliper"
        case .piston: "Piston"
        case .pads: "Brake pads"
        case .disc: "Disc"
        }
    }

    var detail: String {
        switch self {
        case .pedal: "Acts as a lever, increasing the force of your foot."
        case .booster: "Provides additional force so you don't have to press as hard."
        case .masterCylinder: "Pushes against brake fluid, creating pressure."
        case .reservoir: "Holds spare brake fluid, so the system always stays full."
        case .line: "Carries that pressure to the wheel. Every wheel has its own."
        case .caliper: "Reaches over the edge of the disc and squeezes the brake pads against it."
        case .piston: "Fluid pushes it out of the caliper, and it presses the pad against the disc."
        case .pads: "Grip the disc from both sides. The rubbing is what slows you down, and it wears them thinner."
        case .disc: "Spins with the wheel, so slowing it slows the car. You're seeing it edge-on here. Also called a rotor."
        }
    }
}

// MARK: - Brake artwork

/// Draws every brake part for the 2D figures in the "How brakes work" lesson.
/// Everything depends only on how far the pedal is pressed.
enum BrakeArtwork {

    // MARK: Colours

    struct Inks {
        let palette: String
        let cast, castEdge, hollow: Color
        let light, mid, dark, line: Color
        let fluid, pressed, pad, padEdge, glow: Color
        let shoe, sole: Color

        init(_ t: Palette) {
            palette = t.name
            cast = t.surfaceAlt.mix(with: t.mutedText, by: 0.17)
            castEdge = t.borderStrong.mix(with: t.mutedText, by: 0.45)
            hollow = t.card.mix(with: t.surfaceAlt, by: 0.55)
            light = t.card.mix(with: t.mutedText, by: 0.08)
            mid = t.card.mix(with: t.mutedText, by: 0.38)
            dark = t.card.mix(with: t.mutedText, by: 0.72)
            line = t.mutedText.mix(with: t.ink, by: 0.35)
            fluid = t.accent.mix(with: t.card, by: 0.62)
            pressed = t.accent.mix(with: t.card, by: 0.08)
            pad = t.secondary
            padEdge = t.secondary.mix(with: t.ink, by: 0.35)
            glow = t.accent.mix(with: t.secondary, by: 0.35)
            shoe = t.brand
            sole = t.card
        }

        /// Brake fluid, stronger in colour the harder it is squeezed.
        func fluid(_ pressure: Double) -> Color { fluid.mix(with: pressed, by: min(max(pressure, 0), 1)) }
    }

    private static var cachedInks = Inks(Color.theme)
    static var inks: Inks {
        if cachedInks.palette != Color.theme.name { cachedInks = Inks(Color.theme) }
        return cachedInks
    }

    // MARK: Drawing helpers

    static func smooth(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }

    private static func box(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, r: CGFloat = 0) -> Path {
        Path(roundedRect: CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), cornerRadius: r, style: .continuous)
    }

    /// A closed outline whose corners are each rounded by their own radius.
    private static func outline(_ points: [(x: CGFloat, y: CGFloat, r: CGFloat)]) -> Path {
        var path = Path()
        let n = points.count
        let first = points[0], last = points[n - 1]
        path.move(to: CGPoint(x: (first.x + last.x) / 2, y: (first.y + last.y) / 2))
        for i in 0..<n {
            let here = points[i], next = points[(i + 1) % n]
            path.addArc(tangent1End: CGPoint(x: here.x, y: here.y), tangent2End: CGPoint(x: next.x, y: next.y), radius: here.r)
        }
        path.closeSubpath()
        return path
    }

    /// Metal that is round about a level axis, lit from above.
    private static func tube(_ top: CGFloat, _ bottom: CGFloat, light: Color, mid: Color, dark: Color) -> GraphicsContext.Shading {
        .linearGradient(
            Gradient(stops: [.init(color: mid, location: 0), .init(color: light, location: 0.28),
                             .init(color: mid, location: 0.72), .init(color: dark, location: 1)]),
            startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)
        )
    }

    // MARK: Pedal

    struct Pedal {
        let pivot: CGPoint
        /// From the pivot down to the pushrod, and down to the pad.
        let rodDrop, padDrop: CGFloat
        /// Radians, positive once the pad has swung away from the driver.
        let swing: Double

        func at(_ drop: CGFloat) -> CGPoint {
            CGPoint(x: pivot.x + drop * sin(swing), y: pivot.y + drop * cos(swing))
        }
        /// Where the pushrod starts. The rod itself stays level.
        var rodX: CGFloat { pivot.x + rodDrop * tan(swing) }
    }

    static func drawPedal(_ ctx: GraphicsContext, _ pedal: Pedal, hair: CGFloat = 1) {
        let ink = inks
        let end = pedal.at(pedal.padDrop)
        var arm = Path()
        arm.move(to: pedal.pivot)
        arm.addLine(to: end)
        ctx.stroke(arm, with: .color(ink.line), style: StrokeStyle(lineWidth: 7, lineCap: .round))
        ctx.stroke(arm, with: .color(ink.dark), style: StrokeStyle(lineWidth: 7 - 2 * hair, lineCap: .round))

        // The rubber pad, square to the sole of the shoe.
        var pad = ctx
        pad.translateBy(x: end.x, y: end.y)
        pad.rotate(by: .radians(-pedal.swing + 0.5))
        let plate = box(-7, -15, 0, 15, r: 2.5)
        pad.fill(plate, with: .color(ink.line))
        for y in stride(from: -10.0, through: 10, by: 5) {
            pad.fill(box(-7.5, y - 0.7, -4.5, y + 0.7), with: .color(ink.mid))
        }

        let pin = Path(ellipseIn: CGRect(x: pedal.pivot.x - 5, y: pedal.pivot.y - 5, width: 10, height: 10))
        ctx.fill(pin, with: .color(ink.light))
        ctx.stroke(pin, with: .color(ink.line), lineWidth: hair)
    }

    static func drawShoe(_ ctx: GraphicsContext, on pedal: Pedal, hair: CGFloat = 1) {
        let ink = inks
        let end = pedal.at(pedal.padDrop)
        var shoe = ctx
        shoe.translateBy(x: end.x, y: end.y)
        shoe.rotate(by: .radians(-pedal.swing + 0.5))
        shoe.translateBy(x: -7.5, y: 0)
        shoe.rotate(by: .degrees(-90))
        shoe.scaleBy(x: 0.84, y: 0.84)
        shoe.translateBy(x: -39, y: 0)

        // Side view with the toe to the right and the sole along y = 0.
        let sock = box(4, -39, 19, -18, r: 3)
        shoe.fill(sock, with: .color(ink.light))
        shoe.stroke(sock, with: .color(ink.castEdge), lineWidth: hair)
        var upper = Path()
        upper.move(to: CGPoint(x: 1.5, y: -4))
        upper.addQuadCurve(to: CGPoint(x: 1, y: -27), control: CGPoint(x: -1.5, y: -16))
        upper.addQuadCurve(to: CGPoint(x: 21, y: -26), control: CGPoint(x: 11, y: -22))
        upper.addQuadCurve(to: CGPoint(x: 40, y: -15), control: CGPoint(x: 28, y: -17))
        upper.addQuadCurve(to: CGPoint(x: 53, y: -4), control: CGPoint(x: 53, y: -13))
        upper.closeSubpath()
        shoe.fill(upper, with: .color(ink.shoe))
        for i in 0..<3 {
            var lace = Path()
            let x = 23.5 + Double(i) * 4.6, y = -22.5 + Double(i) * 2.2
            lace.move(to: CGPoint(x: x, y: y))
            lace.addLine(to: CGPoint(x: x - 2.6, y: y + 5))
            shoe.stroke(lace, with: .color(ink.sole), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
        let sole = box(0, -5, 54, 0, r: 2.5)
        shoe.fill(sole, with: .color(ink.sole))
        shoe.stroke(sole, with: .color(ink.line), lineWidth: hair)
    }

    static func drawPushrod(_ ctx: GraphicsContext, from x0: CGFloat, to x1: CGFloat, y: CGFloat, hair: CGFloat = 1) {
        let ink = inks
        let rod = box(x0, y - 2.5, x1, y + 2.5, r: 1)
        ctx.fill(rod, with: tube(y - 2.5, y + 2.5, light: ink.light, mid: ink.mid, dark: ink.dark))
        ctx.stroke(rod, with: .color(ink.line), lineWidth: hair * 0.8)
        let eye = Path(ellipseIn: CGRect(x: x0 - 3.5, y: y - 3.5, width: 7, height: 7))
        ctx.fill(eye, with: .color(ink.light))
        ctx.stroke(eye, with: .color(ink.line), lineWidth: hair)
    }

    // MARK: Master cylinder

    /// A cylinder cut open lengthways: walls, fluid, and the piston pushing on it.
    /// The far end is closed except for an outlet `outlet` high.
    static func drawCylinder(_ ctx: GraphicsContext, x0: CGFloat, x1: CGFloat, y: CGFloat, bore: CGFloat, wall: CGFloat,
                             outlet: CGFloat, pistonX: CGFloat, pistonLength: CGFloat, pressure: Double, hair: CGFloat = 1) {
        let ink = inks
        let body = box(x0, y - bore - wall, x1, y + bore + wall, r: 3)
        ctx.fill(body, with: .color(ink.cast))
        ctx.stroke(body, with: .color(ink.castEdge), lineWidth: hair)
        ctx.fill(box(x0 - hair, y - bore, x1 - wall, y + bore), with: .color(ink.hollow))
        ctx.fill(box(pistonX + pistonLength, y - bore, x1 - wall, y + bore), with: .color(ink.fluid(pressure)))
        ctx.fill(box(x1 - wall - 0.5, y - outlet, x1 + hair, y + outlet), with: .color(ink.fluid(pressure)))
        let piston = box(pistonX, y - bore, pistonX + pistonLength, y + bore, r: 1.5)
        ctx.fill(piston, with: tube(y - bore, y + bore, light: ink.light, mid: ink.mid, dark: ink.dark))
        ctx.stroke(piston, with: .color(ink.line), lineWidth: hair)
        // Rubber cup that keeps the fluid ahead of the piston.
        ctx.fill(box(pistonX + pistonLength - 3, y - bore, pistonX + pistonLength - 0.5, y + bore), with: .color(ink.line))
    }

    // MARK: Brake line

    static func drawLine(_ ctx: GraphicsContext, _ path: Path, width: CGFloat = 7, filled: Double, hair: CGFloat = 1) {
        let ink = inks
        func pen(_ w: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: w, lineCap: .butt, lineJoin: .round) }
        ctx.stroke(path, with: .color(ink.castEdge), style: pen(width))
        ctx.stroke(path, with: .color(ink.light), style: pen(width - 2 * hair))
        ctx.stroke(path, with: .color(ink.fluid(0)), style: pen(width - 3.4))
        if filled > 0 {
            ctx.stroke(path.trimmedPath(from: 0, to: filled), with: .color(ink.fluid(1)), style: pen(width - 3.4))
        }
    }

    // MARK: Caliper

    /// A floating caliper cut through its piston, hooked over the rim of the disc.
    /// Measured from the middle of the disc (x) and the piston's centre line (y, down).
    struct Caliper {
        enum Inlet { case top, side }

        var origin: CGPoint
        var scale: CGFloat = 1
        /// Gap between each pad and the disc when released.
        var gap: CGFloat = 2.5
        /// 0 released, 1 touching the disc.
        var clamp: Double = 0
        /// How hard the fluid is squeezed.
        var pressure: Double = 0
        /// How far the disc reaches below the centre line.
        var discDrop: CGFloat = 74
        var inlet: Inlet = .top
        var hair: CGFloat = 1

        static let bore: CGFloat = 27

        /// The piston pushes one pad in while the body slides back and pulls in the other.
        var slide: CGFloat { -gap * clamp }
        var pistonFront: CGFloat { -18 - gap * (1 - clamp) }

        /// A point on the drawing the caliper sits in.
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: origin.x + x * scale, y: origin.y + y * scale) }
        func area(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGRect {
            CGRect(x: p(x0, y0).x, y: p(x0, y0).y, width: (x1 - x0) * scale, height: (y1 - y0) * scale)
        }
        /// Where the brake line meets the body.
        var port: CGPoint { inlet == .top ? p(-56 + slide, -58) : p(-72 + slide, 0) }

        func bounds(_ part: BrakePart) -> CGRect {
            switch part {
            case .piston: area(pistonFront - 30, -27, pistonFront, 27)
            case .pads: area(-19 - gap, -32, 19 + gap, 32)
            case .disc: area(-8, -42, 8, discDrop)
            default: area(-73 + slide, -59, 33 + gap, 41)
            }
        }
    }

    static func drawCaliper(_ context: GraphicsContext, _ c: Caliper, only: BrakePart? = nil) {
        let ink = inks
        var ctx = context
        ctx.translateBy(x: c.origin.x, y: c.origin.y)
        ctx.scaleBy(x: c.scale, y: c.scale)
        let hair = c.hair / c.scale
        let b = Caliper.bore
        let gap = c.gap * (1 - c.clamp)
        func wants(_ part: BrakePart) -> Bool { only == nil || only == part }

        if wants(.disc) {
            // Two plates with cooling vanes between them, fading out toward the hub.
            let disc = box(-7, -41, 7, c.discDrop, r: 2.5)
            func fade(_ color: Color) -> GraphicsContext.Shading {
                .linearGradient(Gradient(stops: [.init(color: color, location: 0.8), .init(color: color.opacity(0), location: 1)]),
                                startPoint: CGPoint(x: 0, y: -41), endPoint: CGPoint(x: 0, y: c.discDrop))
            }
            ctx.fill(disc, with: fade(ink.mid))
            ctx.fill(box(-2.5, -37, 2.5, c.discDrop), with: fade(ink.light))
            for y in stride(from: -29.0, to: Double(c.discDrop), by: 12) {
                ctx.fill(box(-2.5, y, 2.5, y + 3), with: fade(ink.mid))
            }
            ctx.stroke(disc, with: fade(ink.line), lineWidth: hair)
        }

        if wants(.caliper) {
            var body = ctx
            body.translateBy(x: c.slide, y: 0)
            let inner = 19 + c.gap
            let shape = outline([
                (-72, -58, 9), (inner + 12, -58, 9), (inner + 12, 36, 4), (inner, 36, 2), (inner, -46, 4), (-24, -46, 4),
                (-24, -b, 1), (-62, -b, 2), (-62, b, 2), (-24, b, 1), (-24, 40, 3), (-72, 40, 7),
            ])
            body.fill(shape, with: .linearGradient(Gradient(colors: [ink.cast.mix(with: ink.light, by: 0.5), ink.cast]),
                                                   startPoint: CGPoint(x: 0, y: -58), endPoint: CGPoint(x: 0, y: 40)))
            body.stroke(shape, with: .color(ink.castEdge), lineWidth: hair)
            // Rubber seals gripping the piston.
            for s: CGFloat in [-1, 1] {
                body.fill(box(-35, min(s * b, s * (b + 3.5)), -31, max(s * b, s * (b + 3.5)), r: 0.8), with: .color(ink.line))
            }
        }

        if only == nil {
            // Fluid behind the piston and in the passage that feeds it.
            let fluid = GraphicsContext.Shading.color(ink.fluid(c.pressure))
            ctx.fill(box(-62 + c.slide, -b, c.pistonFront - 30, b), with: fluid)
            switch c.inlet {
            case .top: ctx.fill(box(-58 + c.slide, -59, -54 + c.slide, -b + 0.5), with: fluid)
            case .side: ctx.fill(box(-73 + c.slide, -2, -61.5 + c.slide, 2), with: fluid)
            }
        }

        if wants(.piston) {
            // A hollow cup, open toward the pad.
            let f = c.pistonFront
            let cup = outline([
                (f - 30, -b, 2), (f, -b, 1), (f, -16, 1), (f - 21, -16, 3),
                (f - 21, 16, 3), (f, 16, 1), (f, b, 1), (f - 30, b, 2),
            ])
            ctx.fill(box(f - 22, -16, f, 16), with: .color(ink.mid))
            ctx.fill(cup, with: tube(-b, b, light: ink.light, mid: ink.mid.mix(with: ink.light, by: 0.4), dark: ink.mid))
            ctx.stroke(cup, with: .color(ink.line), lineWidth: hair)
        }

        if wants(.pads) {
            for s: CGFloat in [-1, 1] {
                let face = s * (7 + gap), back = s * (15 + gap), plate = s * (18.5 + gap)
                let lining = box(min(face, back), -28, max(face, back), 28, r: 1.5)
                ctx.fill(lining, with: .color(ink.pad))
                ctx.stroke(lining, with: .color(ink.padEdge), lineWidth: hair * 0.8)
                ctx.fill(box(min(back, plate), -31, max(back, plate), 31, r: 0.8), with: .color(ink.line))
            }
        }

        if only == nil, c.pressure > 0, c.clamp > 0.9 {
            // Heat where the pads rub.
            for s: CGFloat in [-1, 1] {
                ctx.fill(box(min(s * 1, s * 13), -27, max(s * 1, s * 13), 27, r: 2), with: .linearGradient(
                    Gradient(colors: [ink.glow.opacity(0), ink.glow.opacity(0.9 * c.pressure), ink.glow.opacity(0)]),
                    startPoint: CGPoint(x: s * 1, y: 0), endPoint: CGPoint(x: s * 13, y: 0)))
            }
        }
    }

    /// The disc as you'd see it through the spokes of a wheel.
    static func drawDiscFace(_ ctx: GraphicsContext, centre: CGPoint, radius: CGFloat) {
        let ink = inks
        func ring(_ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r))
        }
        ctx.fill(ring(radius), with: .linearGradient(
            Gradient(colors: [ink.light, ink.mid]),
            startPoint: CGPoint(x: centre.x - radius, y: centre.y - radius),
            endPoint: CGPoint(x: centre.x + radius, y: centre.y + radius)))
        ctx.stroke(ring(radius), with: .color(ink.line), lineWidth: 0.8)
        ctx.stroke(ring(radius * 0.8), with: .color(ink.mid), lineWidth: 0.6)
        ctx.fill(ring(radius * 0.5), with: .color(ink.cast))
        ctx.stroke(ring(radius * 0.5), with: .color(ink.line), lineWidth: 0.8)
        for i in 0..<5 {
            let a = Double(i) * .pi * 2 / 5 - .pi / 2, r = radius * 0.33
            ctx.fill(Path(ellipseIn: CGRect(x: centre.x + r * cos(a) - 1, y: centre.y + r * sin(a) - 1, width: 2, height: 2)),
                     with: .color(ink.line))
        }
        ctx.fill(ring(radius * 0.14), with: .color(ink.line))
    }

    // MARK: The whole system

    /// Pedal to disc in one picture, at `p` from released (0) to pressed (1). The
    /// pedal moves first, then pressure runs down the line, then the pads clamp.
    struct System {
        static let size = CGSize(width: 330, height: 232)
        private static let axis: CGFloat = 62

        let push, travel, pressure: Double
        let pedal: Pedal
        let caliper: Caliper
        let line: Path
        let hair: CGFloat

        init(_ p: Double, hair: CGFloat = 1) {
            push = smooth(p / 0.35)
            travel = smooth((p - 0.25) / 0.45)
            pressure = smooth((p - 0.66) / 0.16)
            self.hair = hair
            pedal = Pedal(pivot: CGPoint(x: 66, y: 12), rodDrop: 50, padDrop: 104, swing: -0.13 + 0.24 * push)
            caliper = Caliper(origin: CGPoint(x: 290, y: 166), scale: 0.92, gap: 3, clamp: smooth((p - 0.68) / 0.22),
                              pressure: pressure, discDrop: 72, hair: hair)
            let port = caliper.port
            var route = Path()
            route.move(to: CGPoint(x: 206, y: Self.axis))
            route.addArc(tangent1End: CGPoint(x: port.x, y: Self.axis), tangent2End: port, radius: 12)
            route.addLine(to: port)
            line = route
        }

        static let parts: [BrakePart] = [.pedal, .booster, .masterCylinder, .reservoir, .line, .caliper, .pads, .disc]

        func draw(_ ctx: GraphicsContext) {
            for part in [BrakePart.line, .reservoir, .masterCylinder] { draw(part, ctx) }
            drawPushrod(ctx, from: pedal.rodX, to: 96, y: Self.axis, hair: hair)
            draw(.booster, ctx)
            drawPedal(ctx, pedal, hair: hair)
            drawShoe(ctx, on: pedal, hair: hair)
            drawCaliper(ctx, caliper)
        }

        func draw(_ part: BrakePart, _ ctx: GraphicsContext) {
            let ink = inks, y = Self.axis
            switch part {
            case .pedal:
                drawPedal(ctx, pedal, hair: hair)
            case .booster:
                // Two pressed-steel shells joined at a rim.
                let shell = outline([(94, y - 24, 6), (102, y - 38, 10), (134, y - 38, 14), (140, y - 14, 8),
                                     (140, y + 14, 8), (134, y + 38, 14), (102, y + 38, 10), (94, y + 24, 6)])
                ctx.fill(shell, with: tube(y - 38, y + 38, light: ink.light, mid: ink.mid.mix(with: ink.light, by: 0.35), dark: ink.mid))
                ctx.stroke(shell, with: .color(ink.line), lineWidth: hair)
                let rim = box(113, y - 41, 119, y + 41, r: 2)
                ctx.fill(rim, with: tube(y - 41, y + 41, light: ink.light, mid: ink.mid, dark: ink.dark))
                ctx.stroke(rim, with: .color(ink.line), lineWidth: hair)
            case .masterCylinder:
                let flange = box(139, y - 15, 144, y + 15, r: 1.5)
                ctx.fill(flange, with: .color(ink.mid))
                ctx.stroke(flange, with: .color(ink.line), lineWidth: hair)
                drawCylinder(ctx, x0: 143, x1: 207, y: y, bore: 7, wall: 4, outlet: 1.8,
                             pistonX: 147 + 12 * push, pistonLength: 11, pressure: push, hair: hair)
            case .reservoir:
                for x: CGFloat in [171, 193] {
                    ctx.fill(box(x - 3.5, 43, x + 3.5, y - 11, r: 1), with: .color(ink.fluid(0)))
                    ctx.stroke(box(x - 3.5, 43, x + 3.5, y - 11, r: 1), with: .color(ink.castEdge), lineWidth: hair)
                }
                let tank = box(158, 15, 206, 45, r: 6)
                ctx.fill(tank, with: .color(ink.light))
                var inside = ctx
                inside.clip(to: box(160.5, 17.5, 203.5, 42.5, r: 4))
                inside.fill(box(158, 25 + 1.5 * push, 206, 45), with: .color(ink.fluid(0)))
                ctx.stroke(tank, with: .color(ink.castEdge), lineWidth: hair)
                ctx.fill(box(172, 7, 192, 15.5, r: 2.5), with: .color(ink.line))
            case .line:
                drawLine(ctx, line, filled: travel, hair: hair)
            case .caliper, .piston, .pads, .disc:
                drawCaliper(ctx, caliper, only: part)
            }
        }

        func bounds(_ part: BrakePart) -> CGRect {
            switch part {
            case .pedal:
                let end = pedal.at(pedal.padDrop)
                return CGRect(x: min(end.x - 14, 58), y: 6, width: max(end.x + 8, 72) - min(end.x - 14, 58), height: end.y + 10)
            case .booster: return CGRect(x: 93, y: 20, width: 48, height: 84)
            case .masterCylinder: return CGRect(x: 138, y: 46, width: 70, height: 32)
            case .reservoir: return CGRect(x: 157, y: 6, width: 50, height: 46)
            case .line: return line.boundingRect.insetBy(dx: -4, dy: -4)
            default: return caliper.bounds(part)
            }
        }

        func part(at point: CGPoint) -> BrakePart? {
            // Small parts first, with a little room for a fingertip; the caliper last.
            [.pads, .line, .reservoir, .masterCylinder, .booster, .pedal, .caliper, .disc].first {
                bounds($0).insetBy(dx: $0 == .pads || $0 == .caliper ? 0 : -5, dy: $0 == .pads ? 0 : -3).contains(point)
            }
        }
    }
}

/// One brake part cut out of the drawing and scaled to fit.
struct BrakePartPicture: View {
    let part: BrakePart

    var body: some View {
        Canvas { ctx, size in
            if part == .disc {
                // Edge-on it's only a sliver, so the key shows its face.
                BrakeArtwork.drawDiscFace(ctx, centre: CGPoint(x: size.width / 2, y: size.height / 2), radius: size.height / 2 - 0.5)
                return
            }
            var area = BrakeArtwork.System(0).bounds(part)
            if part == .pedal {
                // Just the foot end, where the pad is.
                area = CGRect(x: area.minX, y: area.maxY - 58, width: area.width, height: 58)
                ctx.clip(to: Path(CGRect(origin: .zero, size: size)))
            }
            let scale = min(size.width / area.width, size.height / area.height)
            var scene = ctx
            scene.translateBy(x: size.width / 2 - area.midX * scale, y: size.height / 2 - area.midY * scale)
            scene.scaleBy(x: scale, y: scale)
            BrakeArtwork.System(0, hair: 0.8 / scale).draw(part, scene)
        }
        .accessibilityHidden(true)
    }
}
