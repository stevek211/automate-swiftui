import SwiftUI

// MARK: - Suspension parts

/// The parts a learner can pick out on a front suspension.
enum SuspensionPart: String, CaseIterable, LessonPart {
    case spring, shock, arm, knuckle

    var title: String {
        switch self {
        case .spring: "Spring"
        case .shock: "Shock absorber"
        case .arm: "Control arm"
        case .knuckle: "Steering knuckle"
        }
    }

    var detail: String {
        switch self {
        case .spring: "Supports your car's weight and cushions the impact when you drive over a bump."
        case .shock: "Slows down the spring's movement so your car doesn't keep bouncing after a bump."
        case .arm: "Connects the wheel to your car and guides it as it moves up and down."
        case .knuckle: "Holds the wheel and joins it to the shock absorber and control arm. It turns when you steer."
        }
    }
}

// MARK: - Suspension artwork

/// Draws the 2D pictures in the "How suspension works" lesson: the cars going over a bump
/// and the small pictures in the 3D model's key. Colours match the 3D model.
enum SuspensionArtwork {

    // MARK: Colours

    struct Inks {
        let palette: String
        let spring, springBack, springShine: Color
        let shock, shockShine, shockEdge: Color
        let arm, armEdge: Color
        let body, bodyLow, bodyEdge, glass, seat, lamp, tail: Color
        let tyre, tread, rim, rimEdge: Color
        let road, roadLine, inside, person: Color

        init(_ t: Palette) {
            palette = t.name
            spring = t.brand
            springBack = t.brand.mix(with: t.ink, by: 0.42)
            springShine = t.brand.mix(with: t.card, by: 0.5)
            shock = t.secondary
            shockShine = t.secondary.mix(with: t.card, by: 0.42)
            shockEdge = t.secondary.mix(with: t.ink, by: 0.4)
            arm = t.accent
            armEdge = t.accent.mix(with: t.ink, by: 0.4)
            body = t.card.mix(with: t.mutedText, by: 0.16)
            bodyLow = t.card.mix(with: t.mutedText, by: 0.34)
            bodyEdge = t.mutedText.mix(with: t.ink, by: 0.2)
            glass = t.card.mix(with: t.brand, by: 0.14)
            seat = t.card.mix(with: t.mutedText, by: 0.5)
            lamp = t.accent.mix(with: t.card, by: 0.55)
            tail = t.danger.mix(with: t.card, by: 0.25)
            tyre = t.ink.mix(with: t.mutedText, by: 0.12)
            tread = t.ink.mix(with: t.mutedText, by: 0.5)
            rim = t.card.mix(with: t.mutedText, by: 0.12)
            rimEdge = t.mutedText
            road = t.surfaceAlt.mix(with: t.mutedText, by: 0.42)
            roadLine = t.card.mix(with: t.surfaceAlt, by: 0.3)
            inside = t.card.mix(with: t.mutedText, by: 0.05)
            person = t.ink.mix(with: t.mutedText, by: 0.45)
        }
    }

    private static var cachedInks = Inks(Color.theme)
    static var inks: Inks {
        if cachedInks.palette != Color.theme.name { cachedInks = Inks(Color.theme) }
        return cachedInks
    }

    private static func box(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, r: CGFloat = 0) -> Path {
        Path(roundedRect: CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), cornerRadius: r, style: .continuous)
    }

    private static func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    }

    /// Something round about an upright axis, lit from the left.
    private static func round(_ r: CGFloat, shine: Color, base: Color, edge: Color) -> GraphicsContext.Shading {
        .linearGradient(Gradient(stops: [.init(color: base, location: 0), .init(color: shine, location: 0.3),
                                         .init(color: base, location: 0.65), .init(color: edge, location: 1)]),
                        startPoint: CGPoint(x: -r, y: 0), endPoint: CGPoint(x: r, y: 0))
    }

    // MARK: Spring and shock absorber

    /// A spring standing between two points, with or without a shock absorber inside it.
    struct Strut {
        var bottom: CGPoint
        var top: CGPoint
        /// Half the spring's width.
        var radius: CGFloat = 9
        var wire: CGFloat = 3
        var turns = 4.5
        /// How far up the strut the spring starts, in points.
        var seat: CGFloat = 16
        var hair: CGFloat = 1
        var length: CGFloat { hypot(top.x - bottom.x, top.y - bottom.y) }
        /// Where the shock absorber's body stops and its rod carries on.
        var sleeve: CGFloat = 25
    }

    static func drawStrut(_ context: GraphicsContext, _ s: Strut, spring: Bool = true, shock: Bool) {
        let ink = inks, metal = BrakeArtwork.inks
        var ctx = context
        ctx.translateBy(x: s.bottom.x, y: s.bottom.y)
        ctx.rotate(by: .radians(atan2(s.top.x - s.bottom.x, s.bottom.y - s.top.y)))
        let length = s.length, r = s.radius

        if spring { drawCoil(ctx, s, front: false) }
        if shock {
            let rod = box(-r * 0.2, -length, r * 0.2, -s.sleeve + 2)
            ctx.fill(rod, with: round(r * 0.2, shine: metal.light, base: metal.mid, edge: metal.dark))
            ctx.stroke(rod, with: .color(metal.line), lineWidth: s.hair * 0.7)
            let body = box(-r * 0.46, -s.sleeve, r * 0.46, 2, r: r * 0.16)
            ctx.fill(body, with: round(r * 0.46, shine: ink.shockShine, base: ink.shock, edge: ink.shockEdge))
            ctx.stroke(body, with: .color(ink.shockEdge), lineWidth: s.hair)
        }
        if spring {
            // Plates that hold the spring's two ends.
            for y in [-s.seat + s.wire * 0.5, -length] {
                let plate = box(-r - s.wire * 0.6, y - s.wire * 0.1, r + s.wire * 0.6, y + s.wire * 0.75, r: s.wire * 0.35)
                ctx.fill(plate, with: .color(metal.dark))
            }
            drawCoil(ctx, s, front: true)
        }
    }

    /// The near or far half of every turn of the coil.
    private static func drawCoil(_ ctx: GraphicsContext, _ s: Strut, front: Bool) {
        let ink = inks
        let low = s.seat + s.wire * 0.4, high = s.length - s.wire * 0.7
        let halves = Int(s.turns * 2)
        for half in 0..<halves where (half % 2 == 0) == front {
            var strand = Path()
            for i in 0...14 {
                let turn = (Double(half) + Double(i) / 14) / 2
                let point = CGPoint(x: -s.radius * cos(turn * 2 * .pi), y: -(low + (high - low) * turn / s.turns))
                if i == 0 { strand.move(to: point) } else { strand.addLine(to: point) }
            }
            let round = StrokeStyle(lineWidth: s.wire, lineCap: .round, lineJoin: .round)
            ctx.stroke(strand, with: .color(front ? ink.spring : ink.springBack), style: round)
            if front {
                ctx.stroke(strand.offsetBy(dx: -s.wire * 0.08, dy: -s.wire * 0.2), with: .color(ink.springShine),
                           style: StrokeStyle(lineWidth: s.wire * 0.28, lineCap: .round))
            }
        }
    }

    // MARK: Wheel

    static func drawWheel(_ context: GraphicsContext, at centre: CGPoint, radius r: CGFloat, turn: Double) {
        let ink = inks
        var ctx = context
        ctx.translateBy(x: centre.x, y: centre.y)
        ctx.fill(circle(.zero, r), with: .color(ink.tyre))
        ctx.stroke(circle(.zero, r * 0.83), with: .color(ink.tread), lineWidth: r * 0.03)
        ctx.fill(circle(.zero, r * 0.68), with: .color(ink.tread))
        ctx.stroke(circle(.zero, r * 0.65), with: .color(ink.rim), lineWidth: r * 0.09)

        ctx.rotate(by: .radians(turn))
        for i in 0..<5 {
            var spoke = ctx
            spoke.rotate(by: .radians(Double(i) * 2 * .pi / 5))
            for side: CGFloat in [-1, 1] {
                var bar = Path()
                bar.move(to: CGPoint(x: side * r * 0.06, y: -r * 0.1))
                bar.addLine(to: CGPoint(x: side * r * 0.15, y: -r * 0.62))
                spoke.stroke(bar, with: .color(ink.rim), style: StrokeStyle(lineWidth: r * 0.105, lineCap: .round))
            }
        }
        ctx.fill(circle(.zero, r * 0.2), with: .color(ink.rim))
        ctx.stroke(circle(.zero, r * 0.2), with: .color(ink.rimEdge), lineWidth: r * 0.035)
    }

    // MARK: Car

    /// A small car seen from the side, heading right, with its wings cut away to show the
    /// springs. x runs from the middle of the car, y is measured up from the road as a negative.
    enum Car {
        static let axle: CGFloat = 77
        static let wheelRadius: CGFloat = 18.5
        /// Where each strut is bolted to the body.
        static let mount: CGFloat = -71

        static let shell: Path = {
            var p = Path()
            p.move(to: CGPoint(x: 112, y: -15))
            p.addQuadCurve(to: CGPoint(x: 120, y: -26), control: CGPoint(x: 120, y: -15))
            p.addCurve(to: CGPoint(x: 107, y: -67), control1: CGPoint(x: 121, y: -48), control2: CGPoint(x: 119, y: -62))
            p.addQuadCurve(to: CGPoint(x: 56, y: -77), control: CGPoint(x: 86, y: -75))
            p.addCurve(to: CGPoint(x: 6, y: -103), control1: CGPoint(x: 42, y: -92), control2: CGPoint(x: 30, y: -102))
            p.addCurve(to: CGPoint(x: -92, y: -98), control1: CGPoint(x: -30, y: -106), control2: CGPoint(x: -70, y: -104))
            p.addCurve(to: CGPoint(x: -113, y: -66), control1: CGPoint(x: -102, y: -94), control2: CGPoint(x: -108, y: -80))
            p.addCurve(to: CGPoint(x: -117, y: -26), control1: CGPoint(x: -117, y: -56), control2: CGPoint(x: -118, y: -40))
            p.addQuadCurve(to: CGPoint(x: -108, y: -15), control: CGPoint(x: -117, y: -15))
            p.closeSubpath()
            return p
        }()

        /// The opening over each wheel: a wheel arch that carries on up to the strut's mount.
        static func opening(_ x: CGFloat) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: x - 26, y: -8))
            p.addLine(to: CGPoint(x: x - 26, y: -24))
            p.addCurve(to: CGPoint(x: x - 15, y: -58), control1: CGPoint(x: x - 26, y: -40), control2: CGPoint(x: x - 15, y: -40))
            p.addQuadCurve(to: CGPoint(x: x - 9, y: -69), control: CGPoint(x: x - 15, y: -69))
            p.addLine(to: CGPoint(x: x + 9, y: -69))
            p.addQuadCurve(to: CGPoint(x: x + 15, y: -58), control: CGPoint(x: x + 15, y: -69))
            p.addCurve(to: CGPoint(x: x + 26, y: -24), control1: CGPoint(x: x + 15, y: -40), control2: CGPoint(x: x + 26, y: -40))
            p.addLine(to: CGPoint(x: x + 26, y: -8))
            p.closeSubpath()
            return p
        }

        static let frontWindow: Path = {
            var p = Path()
            p.move(to: CGPoint(x: 45, y: -76))
            p.addQuadCurve(to: CGPoint(x: 5, y: -97), control: CGPoint(x: 29, y: -95))
            p.addLine(to: CGPoint(x: -23, y: -98))
            p.addLine(to: CGPoint(x: -23, y: -75))
            p.closeSubpath()
            return p
        }()

        static let rearWindow: Path = {
            var p = Path()
            p.move(to: CGPoint(x: -30, y: -75))
            p.addLine(to: CGPoint(x: -30, y: -98))
            p.addQuadCurve(to: CGPoint(x: -86, y: -94), control: CGPoint(x: -64, y: -98))
            p.addQuadCurve(to: CGPoint(x: -99, y: -74), control: CGPoint(x: -95, y: -86))
            p.closeSubpath()
            return p
        }()
    }

    /// The car's body, in the car's own coordinates. The caller moves and tilts it.
    static func drawCarBody(_ ctx: GraphicsContext) {
        let ink = inks
        ctx.fill(Car.shell, with: .linearGradient(Gradient(colors: [ink.body, ink.body, ink.bodyLow]),
                                                 startPoint: CGPoint(x: 0, y: -104), endPoint: CGPoint(x: 0, y: -14)))

        // Cabin: driver, seats and wheel, seen through the glass.
        for window in [Car.frontWindow, Car.rearWindow] { ctx.fill(window, with: .color(ink.glass)) }
        var cabin = ctx
        cabin.clip(to: Car.frontWindow)
        cabin.fill(box(-15, -90, -8, -70, r: 3), with: .color(ink.seat))
        cabin.fill(box(-10, -80, 9, -60, r: 7), with: .color(ink.person))
        cabin.fill(circle(CGPoint(x: 1, y: -87), 5.6), with: .color(ink.person))
        var steering = Path()
        steering.move(to: CGPoint(x: 17, y: -82))
        steering.addLine(to: CGPoint(x: 21, y: -73))
        cabin.stroke(steering, with: .color(ink.person), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        var back = ctx
        back.clip(to: Car.rearWindow)
        back.fill(box(-75, -89, -68, -70, r: 3), with: .color(ink.seat))
        for window in [Car.frontWindow, Car.rearWindow] { ctx.stroke(window, with: .color(ink.bodyEdge), lineWidth: 0.8) }

        // Doors, handles and lights.
        var seams = Path()
        seams.move(to: CGPoint(x: 41, y: -73)); seams.addQuadCurve(to: CGPoint(x: 39, y: -20), control: CGPoint(x: 45, y: -44))
        seams.move(to: CGPoint(x: -26.5, y: -73)); seams.addLine(to: CGPoint(x: -26.5, y: -20))
        ctx.stroke(seams, with: .color(ink.bodyEdge.opacity(0.45)), lineWidth: 0.8)
        for x: CGFloat in [-20, -44] { ctx.fill(box(x, -66, x + 10, -63.5, r: 1.2), with: .color(ink.bodyEdge.opacity(0.7))) }
        var front = ctx
        front.clip(to: Car.shell)
        front.fill(box(106, -58, 124, -49, r: 4), with: .color(ink.lamp))
        front.fill(box(-122, -66, -109, -52, r: 3), with: .color(ink.tail))
        ctx.stroke(Car.shell, with: .color(ink.bodyEdge), lineWidth: 1.2)

        for x in [-Car.axle, Car.axle] {
            let gap = Car.opening(x)
            // Only where the opening cuts through the body, plus a sliver to hide the sill's outline.
            var cut = ctx
            cut.clip(to: Path(CGRect(x: x - 30, y: -80, width: 60, height: 65.7)))
            cut.fill(gap, with: .color(ink.inside))
            cut.stroke(gap, with: .color(ink.bodyEdge), lineWidth: 1)
        }
    }

    // MARK: Key pictures

    static func drawKeyPicture(_ part: SuspensionPart, _ context: GraphicsContext, size: CGSize) {
        let ink = inks, metal = BrakeArtwork.inks
        var ctx = context
        ctx.translateBy(x: size.width / 2, y: size.height / 2)
        switch part {
        case .spring:
            drawStrut(ctx, Strut(bottom: CGPoint(x: 0, y: 18.5), top: CGPoint(x: 0, y: -18), radius: 11, wire: 3.6,
                                 turns: 4.5, seat: 1.5, hair: 0.8), shock: false)
        case .shock:
            drawStrut(ctx, Strut(bottom: CGPoint(x: -15, y: 14), top: CGPoint(x: 15, y: -14), radius: 13,
                                 hair: 0.8, sleeve: 25), spring: false, shock: true)
            for (p, r) in [(CGPoint(x: -17.5, y: 16), CGFloat(3.4)), (CGPoint(x: 16.5, y: -15.5), 3.4)] {
                ctx.fill(circle(p, r), with: .color(metal.mid))
                ctx.stroke(circle(p, r), with: .color(metal.line), lineWidth: 0.8)
            }
        case .arm:
            // From above: two legs from the car that meet at the wheel.
            let joint = CGPoint(x: 20, y: 0)
            var legs = Path()
            for side: CGFloat in [-1, 1] {
                legs.move(to: CGPoint(x: -18, y: side * 13))
                legs.addQuadCurve(to: joint, control: CGPoint(x: 0, y: side * 5))
            }
            legs.move(to: CGPoint(x: -5, y: -7)); legs.addLine(to: CGPoint(x: -5, y: 7))
            ctx.stroke(legs, with: .color(ink.armEdge), style: StrokeStyle(lineWidth: 7.6, lineCap: .round))
            ctx.stroke(legs, with: .color(ink.arm), style: StrokeStyle(lineWidth: 6, lineCap: .round))
            for p in [CGPoint(x: -18, y: -13), CGPoint(x: -18, y: 13), joint] {
                ctx.fill(circle(p, 5.6), with: .color(ink.arm))
                ctx.stroke(circle(p, 5.6), with: .color(ink.armEdge), lineWidth: 0.8)
                ctx.fill(circle(p, 2.6), with: .color(metal.line))
            }
        case .knuckle:
            var post = Path()
            post.move(to: CGPoint(x: 6, y: -17)); post.addQuadCurve(to: CGPoint(x: 0, y: 0), control: CGPoint(x: 5, y: -8))
            post.addQuadCurve(to: CGPoint(x: 4, y: 17), control: CGPoint(x: 1, y: 10))
            post.move(to: .zero); post.addLine(to: CGPoint(x: -18, y: 4))
            ctx.stroke(post, with: .color(metal.line), style: StrokeStyle(lineWidth: 8.6, lineCap: .round))
            ctx.stroke(post, with: .color(metal.mid), style: StrokeStyle(lineWidth: 7, lineCap: .round))
            ctx.fill(circle(.zero, 10), with: .color(metal.mid))
            ctx.stroke(circle(.zero, 10), with: .color(metal.line), lineWidth: 0.8)
            ctx.fill(circle(.zero, 6), with: .color(metal.light))
            ctx.stroke(circle(.zero, 6), with: .color(metal.line), lineWidth: 0.8)
            for p in [CGPoint(x: 6, y: -17), CGPoint(x: 4, y: 17), CGPoint(x: -18, y: 4)] { ctx.fill(circle(p, 1.7), with: .color(metal.line)) }
        }
    }
}

struct SuspensionPartPicture: View {
    let part: SuspensionPart

    var body: some View {
        Canvas { ctx, size in SuspensionArtwork.drawKeyPicture(part, ctx, size: size) }
            .accessibilityHidden(true)
    }
}
