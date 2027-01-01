import SwiftUI

// MARK: - Engine artwork
//
// Draws the engine for every figure in the "How an engine works" lesson. All
// shapes are in millimetres around the crank centre (y up) and everything that
// moves, gas included, depends only on the crank angle, so scrubbing backwards
// or pausing always shows a correct picture.

enum EngineArtwork {
    private typealias K = EngineKinematics
    private typealias C = CylinderLayout

    // Valve gear, measured up from the deck (the top of the block).
    private static let hb = K.bore / 2
    private static let deck = C.deck
    private static let chamberTop = C.deck + 10
    private static let seatX = K.bore * 0.25
    private static let retainer = C.deck + 60
    private static let rollerRadius = 4.0
    private static let rollerY = C.deck + 67
    private static let camBase = 10.0
    private static let camY = rollerY + rollerRadius + camBase

    // MARK: Colours

    private struct Inks {
        let palette: String
        let cast, castEdge, hollow, jacket: Color
        let light, mid, dark, line: Color
        let piston, pistonShade: Color
        let rod, rodLight, rodDark: Color
        let fresh, warm, bright, flame, core, spent: Color

        init(_ t: Palette) {
            palette = t.name
            cast = t.surfaceAlt.mix(with: t.mutedText, by: 0.17)
            castEdge = t.borderStrong.mix(with: t.mutedText, by: 0.45)
            hollow = t.card.mix(with: t.surfaceAlt, by: 0.55)
            jacket = t.card.mix(with: t.mutedText, by: 0.10)
            light = t.card.mix(with: t.mutedText, by: 0.10)
            mid = t.card.mix(with: t.mutedText, by: 0.42)
            dark = t.card.mix(with: t.mutedText, by: 0.72)
            line = t.mutedText.mix(with: t.ink, by: 0.35)
            piston = t.card.mix(with: t.mutedText, by: 0.04)
            pistonShade = t.card.mix(with: t.mutedText, by: 0.36)
            rod = t.mutedText.mix(with: t.card, by: 0.12)
            rodLight = t.mutedText.mix(with: t.card, by: 0.38)
            rodDark = t.mutedText.mix(with: t.ink, by: 0.35)
            fresh = t.brand
            warm = t.accent
            bright = t.accent.mix(with: t.card, by: 0.22)
            flame = t.secondary.mix(with: t.accent, by: 0.25)
            core = t.accent.mix(with: t.card, by: 0.78)
            spent = t.mutedText
        }
    }

    private static var cachedInks = Inks(Color.theme)
    private static var inks: Inks {
        if cachedInks.palette != Color.theme.name { cachedInks = Inks(Color.theme) }
        return cachedInks
    }

    /// Shading for something round, lit from the upper left.
    private static func round(_ from: CGPoint, _ to: CGPoint, light: Color, mid: Color, dark: Color) -> GraphicsContext.Shading {
        .linearGradient(
            Gradient(stops: [.init(color: mid, location: 0), .init(color: light, location: 0.28),
                             .init(color: mid, location: 0.68), .init(color: dark, location: 1)]),
            startPoint: from, endPoint: to
        )
    }

    private static func smooth(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }

    // MARK: Shapes (millimetres)

    private static func rect(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, r: Double = 0) -> Path {
        Path(roundedRect: CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), cornerRadius: r)
    }

    private static func disc(_ r: Double, x: Double = 0, y: Double = 0) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }

    /// Block and crankcase, cut through the middle of the bore.
    private static let block: Path = {
        let outer = rect(-C.blockHalf, 0, C.blockHalf, deck).union(disc(C.crankcaseRadius))
        let inner = rect(-hb, 0, hb, deck + 1).union(disc(C.crankcaseRadius - 6))
        return outer.subtracting(inner)
    }()

    private static let jackets: Path = {
        var p = Path()
        for s in [-1.0, 1.0] {
            let x = s * 54.5
            p.addPath(rect(x - 3.5, 112, x + 3.5, deck - 9, r: 3.5))
        }
        return p
    }()

    private static let chamber: Path = {
        var p = Path()
        p.move(to: CGPoint(x: -hb, y: deck))
        p.addQuadCurve(to: CGPoint(x: -36, y: chamberTop), control: CGPoint(x: -41, y: chamberTop))
        p.addLine(to: CGPoint(x: 36, y: chamberTop))
        p.addQuadCurve(to: CGPoint(x: hb, y: deck), control: CGPoint(x: 41, y: chamberTop))
        return p // Left open, so its outline doesn't cross the bore.
    }()

    /// A port sweeping from the side of the head down to its valve seat.
    /// `s` is -1 for the intake side and 1 for the exhaust side.
    private static func port(_ s: Double) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: s * (seatX - 11), y: chamberTop))
        p.addCurve(to: CGPoint(x: s * 73, y: deck + 38),
                   control1: CGPoint(x: s * (seatX - 11), y: deck + 28),
                   control2: CGPoint(x: s * (seatX + 6), y: deck + 38))
        p.addLine(to: CGPoint(x: s * 73, y: deck + 21))
        p.addCurve(to: CGPoint(x: s * (seatX + 11), y: chamberTop),
                   control1: CGPoint(x: s * 44, y: deck + 21),
                   control2: CGPoint(x: s * (seatX + 11), y: deck + 20))
        p.closeSubpath()
        return p
    }

    private static let intakePort = port(-1)
    private static let exhaustPort = port(1)
    private static let manifolds = rect(-73, deck + 17, -C.blockHalf, deck + 42, r: 1.5)
        .union(rect(C.blockHalf, deck + 17, 73, deck + 42, r: 1.5))
    private static let head = rect(-C.blockHalf, deck, C.blockHalf, C.headTop, r: 2)
    private static let coverOuter = rect(-54, C.headTop - 8, 54, C.coverTop, r: 14)
    private static let coverInner = rect(-50, C.headTop - 8, 50, C.coverTop - 4, r: 10)

    /// Crank web and counterweight as one casting, crank pin pointing up.
    private static let web: Path = {
        func at(_ r: Double, _ degrees: Double) -> CGPoint {
            CGPoint(x: r * cos(degrees * .pi / 180), y: r * sin(degrees * .pi / 180))
        }
        var p = Path()
        p.addArc(center: CGPoint(x: 0, y: K.crankRadius), radius: 16,
                 startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
        p.addCurve(to: CGPoint(x: 41, y: 1), control1: CGPoint(x: 17.5, y: 24), control2: CGPoint(x: 26, y: 5))
        p.addQuadCurve(to: at(webRadius, -14), control: CGPoint(x: 51, y: -2))
        p.addArc(center: .zero, radius: webRadius, startAngle: .degrees(-14), endAngle: .degrees(-166), clockwise: true)
        p.addQuadCurve(to: CGPoint(x: -41, y: 1), control: CGPoint(x: -51, y: -2))
        p.addCurve(to: CGPoint(x: -16, y: K.crankRadius), control1: CGPoint(x: -26, y: 5), control2: CGPoint(x: -17.5, y: 24))
        p.closeSubpath()
        return p
    }()
    private static let webRadius = 52.0

    /// Connecting rod with its big end at the origin and small end above it.
    private static let rod: Path = {
        let l = K.rodLength
        var shank = Path()
        shank.move(to: CGPoint(x: -11, y: 8))
        shank.addCurve(to: CGPoint(x: -5.5, y: l - 6), control1: CGPoint(x: -7.5, y: 32), control2: CGPoint(x: -6, y: 70))
        shank.addLine(to: CGPoint(x: 5.5, y: l - 6))
        shank.addCurve(to: CGPoint(x: 11, y: 8), control1: CGPoint(x: 6, y: 70), control2: CGPoint(x: 7.5, y: 32))
        shank.closeSubpath()
        return shank.union(disc(14.5)).union(disc(11, y: l))
    }()

    /// The recess down the middle of the rod that makes it an I-beam.
    private static let rodRecess: Path = {
        var p = Path()
        p.move(to: CGPoint(x: -3.4, y: 26))
        p.addLine(to: CGPoint(x: -2.4, y: K.rodLength - 18))
        p.addQuadCurve(to: CGPoint(x: 2.4, y: K.rodLength - 18), control: CGPoint(x: 0, y: K.rodLength - 14))
        p.addLine(to: CGPoint(x: 3.4, y: 26))
        p.addQuadCurve(to: CGPoint(x: -3.4, y: 26), control: CGPoint(x: 0, y: 21))
        p.closeSubpath()
        return p
    }()

    /// Piston around its wrist pin. `arched` opens the skirt to show the rod.
    private static func piston(arched: Bool) -> Path {
        let x = hb - 0.8, top = C.crownToPin, bottom = -C.skirtBelowPin
        var p = Path()
        p.move(to: CGPoint(x: -x, y: bottom + 2))
        p.addLine(to: CGPoint(x: -x, y: top - 2.5))
        p.addQuadCurve(to: CGPoint(x: -x + 2.5, y: top), control: CGPoint(x: -x, y: top))
        p.addLine(to: CGPoint(x: x - 2.5, y: top))
        p.addQuadCurve(to: CGPoint(x: x, y: top - 2.5), control: CGPoint(x: x, y: top))
        p.addLine(to: CGPoint(x: x, y: bottom + 2))
        p.addQuadCurve(to: CGPoint(x: x - 2, y: bottom), control: CGPoint(x: x, y: bottom))
        if arched {
            p.addLine(to: CGPoint(x: 27, y: bottom))
            p.addCurve(to: CGPoint(x: 0, y: -9), control1: CGPoint(x: 23, y: -13), control2: CGPoint(x: 14, y: -9))
            p.addCurve(to: CGPoint(x: -27, y: bottom), control1: CGPoint(x: -14, y: -9), control2: CGPoint(x: -23, y: -13))
        }
        p.addLine(to: CGPoint(x: -x + 2, y: bottom))
        p.addQuadCurve(to: CGPoint(x: -x, y: bottom + 2), control: CGPoint(x: -x, y: bottom))
        p.closeSubpath()
        return p
    }

    private static let archedPiston = piston(arched: true)
    private static let plainPiston = piston(arched: false)

    /// Valve with its seating face at the origin and the stem going up.
    private static let valve: Path = {
        var p = Path()
        p.move(to: CGPoint(x: -13, y: 0))
        p.addLine(to: CGPoint(x: 13, y: 0))
        p.addLine(to: CGPoint(x: 12, y: 2.2))
        p.addQuadCurve(to: CGPoint(x: 1.8, y: 15), control: CGPoint(x: 2.6, y: 4))
        p.addLine(to: CGPoint(x: 1.8, y: retainer - chamberTop + 1))
        p.addLine(to: CGPoint(x: -1.8, y: retainer - chamberTop + 1))
        p.addLine(to: CGPoint(x: -1.8, y: 15))
        p.addQuadCurve(to: CGPoint(x: -12, y: 2.2), control: CGPoint(x: -2.6, y: 4))
        p.closeSubpath()
        return p
    }()

    /// Outline of a cam that gives exactly this valve lift through a roller, as
    /// it looks at crank angle 0. Points sit on the roller's path, moved in by
    /// the roller's radius along the path's normal.
    private static func camOutline(_ lift: (Double) -> Double) -> [CGPoint] {
        func centre(_ a: Double) -> CGPoint {
            let r = camBase + rollerRadius + lift(a)
            let t = -Double.pi / 2 + a / 2 * .pi / 180
            return CGPoint(x: r * cos(t), y: r * sin(t))
        }
        return stride(from: 0.0, to: 720, by: 6).map { a in
            let c = centre(a), before = centre(a - 1), after = centre(a + 1)
            let tx = after.x - before.x, ty = after.y - before.y
            let l = (tx * tx + ty * ty).squareRoot()
            return CGPoint(x: c.x - ty / l * rollerRadius, y: c.y + tx / l * rollerRadius)
        }
    }

    private static let intakeCam = camOutline { K.intakeLift(angle: $0) }
    private static let exhaustCam = camOutline { K.exhaustLift(angle: $0) }

    private static func closed(_ points: [CGPoint]) -> Path {
        var p = Path()
        p.addLines(points)
        p.closeSubpath()
        return p
    }

    private static let intakeCamPath = closed(intakeCam)
    private static let exhaustCamPath = closed(exhaustCam)

    // MARK: One cylinder, seen from the end of the crankshaft

    static func drawCylinder(_ ctx: GraphicsContext, _ L: CylinderLayout, angle: Double) {
        let f = L.frame
        let ink = inks
        let a = K.wrap720(angle)
        let turn = a * .pi / 180
        let pin = K.pinHeight(angle: a)
        let crown = pin + C.crownToPin
        let cp = K.crankPin(angle: a)

        // Hollow crankcase and bore, then the metal around them.
        ctx.fill(f.place(disc(C.crankcaseRadius - 3)), with: .color(ink.hollow))
        ctx.fill(Path(f.box(-hb - 2, 30, hb + 2, deck)), with: .color(ink.hollow))
        if L.showHead {
            drawHead(ctx, f, ink)
            drawGas(ctx, f, ink, angle: a, crown: crown, inPorts: true)
            drawValveGear(ctx, f, ink, angle: a)
        }
        drawBlock(ctx, f, ink)

        // Inside of the piston, seen through the arch in its skirt.
        ctx.fill(Path(f.box(-30, pin - C.skirtBelowPin + 3, 30, pin + 4)), with: .color(ink.mid))

        drawCrank(ctx, f, ink, turn: turn)
        drawRod(ctx, f, ink, cp: cp, pin: pin)
        drawPiston(ctx, f, ink, pin: pin, angle: a, showPin: true)
    }

    /// The same cylinder with the bottom of the crankcase cut off at `sumpTop`, so
    /// an oil pan can sit under it. No gas or spark: the oil lesson is about the metal.
    static let sumpTop = -38.0

    static func drawOpenCylinder(_ ctx: GraphicsContext, _ f: EngineFrame, angle: Double) {
        let ink = inks
        let a = K.wrap720(angle)
        let pin = K.pinHeight(angle: a)

        var cut = ctx
        cut.clip(to: Path(f.box(-C.blockHalf - 20, sumpTop, C.blockHalf + 20, C.coverTop + 4)))
        cut.fill(f.place(disc(C.crankcaseRadius - 3)), with: .color(ink.hollow))
        cut.fill(Path(f.box(-hb - 2, 30, hb + 2, deck)), with: .color(ink.hollow))
        drawHead(cut, f, ink)
        for intake in [true, false] {
            drawValve(cut, f, ink, x: intake ? -seatX : seatX,
                      lift: intake ? K.intakeLift(angle: a) : K.exhaustLift(angle: a),
                      tint: intake ? EngineDrawing.intakeColor : EngineDrawing.exhaustColor)
            drawCam(cut, f, ink, intake: intake, angle: a)
        }
        // Drawn as at angle 0, so there's no spark and no glow on the crown.
        drawPlug(cut, f, ink, angle: 0)
        drawBlock(cut, f, ink)

        ctx.fill(Path(f.box(-30, pin - C.skirtBelowPin + 3, 30, pin + 4)), with: .color(ink.mid))
        drawCrank(ctx, f, ink, turn: a * .pi / 180)
        drawRod(ctx, f, ink, cp: K.crankPin(angle: a), pin: pin)
        drawPiston(ctx, f, ink, pin: pin, angle: 0, showPin: true)
    }

    private static func drawCrank(_ ctx: GraphicsContext, _ f: EngineFrame, _ ink: Inks, turn: Double) {
        let web = f.place(web, turn: turn)
        ctx.fill(web, with: .linearGradient(Gradient(colors: [ink.light, ink.mid]),
                                            startPoint: f.p(-40, 50), endPoint: f.p(40, -50)))
        ctx.stroke(web, with: .color(ink.dark), lineWidth: hairline(f))
        drawJournal(ctx, f, ink, x: 0, y: 0, r: 13)
    }

    private static func drawRod(_ ctx: GraphicsContext, _ f: EngineFrame, _ ink: Inks, cp: (x: Double, y: Double), pin: Double) {
        let tilt = atan2(-cp.x, pin - cp.y)
        let rodPath = f.place(rod, x: cp.x, y: cp.y, turn: tilt)
        ctx.fill(rodPath, with: round(f.p(cp.x / 2 - 13, 70), f.p(cp.x / 2 + 13, 64),
                                      light: ink.rodLight, mid: ink.rod, dark: ink.rodDark))
        ctx.fill(f.place(rodRecess, x: cp.x, y: cp.y, turn: tilt), with: .color(ink.rodDark.opacity(0.55)))
        var split = Path()
        split.move(to: CGPoint(x: -14, y: 0))
        split.addLine(to: CGPoint(x: 14, y: 0))
        ctx.stroke(f.place(split, x: cp.x, y: cp.y, turn: tilt), with: .color(ink.rodDark), lineWidth: hairline(f))
        drawJournal(ctx, f, ink, x: cp.x, y: cp.y, r: 9)
    }

    // MARK: Single parts

    /// Draws one part on its own, exactly where it sits in the whole engine.
    static func drawPart(_ part: EnginePart, _ ctx: GraphicsContext, _ f: EngineFrame, angle: Double) {
        let ink = inks
        let a = K.wrap720(angle)
        let pin = K.pinHeight(angle: a)
        switch part {
        case .intakeValve:
            drawValve(ctx, f, ink, x: -seatX, lift: K.intakeLift(angle: a), tint: EngineDrawing.intakeColor)
        case .exhaustValve:
            drawValve(ctx, f, ink, x: seatX, lift: K.exhaustLift(angle: a), tint: EngineDrawing.exhaustColor)
        case .camshafts:
            drawCam(ctx, f, ink, intake: true, angle: a)
            drawCam(ctx, f, ink, intake: false, angle: a)
        case .sparkPlug:
            drawPlug(ctx, f, ink, angle: a)
        case .piston:
            drawPiston(ctx, f, ink, pin: pin, angle: a, showPin: true)
        case .rod:
            drawRod(ctx, f, ink, cp: K.crankPin(angle: a), pin: pin)
        case .crankshaft:
            drawCrank(ctx, f, ink, turn: a * .pi / 180)
        case .cylinder:
            // Just the tube: its walls, with the bore between them tinted.
            var tube = ctx
            tube.clip(to: Path(f.box(-C.blockHalf - 2, 84, C.blockHalf + 2, deck + 1)))
            tube.fill(Path(f.box(-hb, 84, hb, deck)), with: .color(Color.agPrimary.opacity(0.16)))
            drawBlock(tube, f, ink)
        }
    }

    /// Fades the finished drawing back and redraws one part at full strength.
    static func drawHighlight(_ part: EnginePart, _ ctx: GraphicsContext, _ L: CylinderLayout, size: CGSize, angle: Double) {
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color.theme.card.opacity(0.76)))
        drawPart(part, ctx, L.frame, angle: angle)
    }

    /// The area a part fills at a given angle, in millimetres.
    static func bounds(of part: EnginePart, angle: Double) -> CGRect {
        let a = K.wrap720(angle)
        let pin = K.pinHeight(angle: a), cp = K.crankPin(angle: a)
        func area(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> CGRect {
            CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        }
        switch part {
        case .intakeValve: return area(-seatX - 13, chamberTop - 10, -seatX + 13, retainer + 3)
        case .exhaustValve: return area(seatX - 13, chamberTop - 10, seatX + 13, retainer + 3)
        case .camshafts: return area(-seatX - 20, camY - 20, seatX + 20, camY + 20)
        case .sparkPlug: return area(-6, chamberTop - 6, 6, deck + 63)
        case .piston: return area(-hb, pin - C.skirtBelowPin, hb, pin + C.crownToPin)
        case .rod: return area(min(cp.x, 0) - 14.5, cp.y - 14.5, max(cp.x, 0) + 14.5, pin - C.skirtBelowPin)
        case .crankshaft: return area(-59, -59, 59, 59)
        case .cylinder: return area(-C.blockHalf, 84, C.blockHalf, deck)
        }
    }

    /// The part at a point on the drawing, if there is one.
    static func part(at point: CGPoint, _ L: CylinderLayout, angle: Double) -> EnginePart? {
        let mm = CGPoint(x: (point.x - L.origin.x) / L.frame.scale, y: (L.origin.y - point.y) / L.frame.scale)
        // Small parts first, with a little room for a fingertip; the block last.
        let order: [EnginePart] = [.sparkPlug, .camshafts, .intakeValve, .exhaustValve, .piston, .rod, .crankshaft, .cylinder]
        return order.first { part in
            let slack: CGFloat = part == .cylinder || part == .piston ? 0 : 4
            return bounds(of: part, angle: angle).insetBy(dx: -slack, dy: -slack).contains(mm)
        }
    }

    private static func hairline(_ f: EngineFrame) -> CGFloat { max(0.6, min(1, f.len(1.1))) }

    private static func drawBlock(_ ctx: GraphicsContext, _ f: EngineFrame, _ ink: Inks) {
        let metal = f.place(block)
        ctx.fill(metal, with: .color(ink.cast), style: FillStyle(eoFill: true))
        ctx.stroke(metal, with: .color(ink.castEdge), lineWidth: hairline(f))
        ctx.fill(f.place(jackets), with: .color(ink.jacket))
        ctx.stroke(f.place(jackets), with: .color(ink.castEdge), lineWidth: hairline(f) * 0.8)
        for s in [-1.0, 1.0] {
            // Cylinder liner and head gasket.
            let liner = Path(f.box(min(s * hb, s * (hb + 3.5)), 72, max(s * hb, s * (hb + 3.5)), deck))
            ctx.fill(liner, with: .color(ink.light))
            ctx.stroke(liner, with: .color(ink.castEdge), lineWidth: hairline(f) * 0.8)
            ctx.fill(Path(f.box(min(s * hb, s * C.blockHalf), deck - 1, max(s * hb, s * C.blockHalf), deck + 1)),
                     with: .color(ink.line))
        }
    }

    private static func drawJournal(_ ctx: GraphicsContext, _ f: EngineFrame, _ ink: Inks, x: Double, y: Double, r: Double) {
        let shape = f.place(disc(r, x: x, y: y))
        ctx.fill(shape, with: .linearGradient(Gradient(colors: [ink.piston, ink.mid]),
                                              startPoint: f.p(x - r, y + r), endPoint: f.p(x + r, y - r)))
        ctx.stroke(shape, with: .color(ink.line), lineWidth: hairline(f))
        ctx.fill(f.place(disc(r * 0.28, x: x, y: y)), with: .color(ink.dark))
    }

    private static func drawPiston(_ ctx: GraphicsContext, _ f: EngineFrame, _ ink: Inks,
                                   pin: Double, angle a: Double, showPin: Bool) {
        let body = f.place(showPin ? archedPiston : plainPiston, y: pin)
        ctx.fill(body, with: round(f.p(-hb, 0), f.p(hb, 0), light: ink.piston, mid: ink.light, dark: ink.pistonShade))
        let crown = pin + C.crownToPin

        // Three ring grooves, each with its ring just touching the bore.
        for k in 0..<3 {
            let y = crown - 6 - Double(k) * 5
            ctx.fill(Path(f.box(-hb + 0.8, y - 1.5, hb - 0.8, y + 1.5)), with: .color(ink.dark))
            ctx.fill(Path(f.box(-hb, y - 0.7, hb, y + 0.9)),
                     with: round(f.p(-hb, 0), f.p(hb, 0), light: ink.light, mid: ink.mid, dark: ink.dark))
        }
        ctx.stroke(body, with: .color(ink.line.opacity(0.8)), lineWidth: hairline(f))

        if showPin {
            let boss = f.place(disc(11.5, y: pin))
            ctx.fill(boss, with: .linearGradient(Gradient(colors: [ink.piston, ink.pistonShade]),
                                                 startPoint: f.p(-9, pin + 9), endPoint: f.p(9, pin - 9)))
            ctx.stroke(boss, with: .color(ink.dark), lineWidth: hairline(f))
            let wrist = f.place(disc(7, y: pin))
            ctx.fill(wrist, with: .linearGradient(Gradient(colors: [ink.mid, ink.light]),
                                                  startPoint: f.p(-6, pin + 6), endPoint: f.p(6, pin - 6)))
            ctx.stroke(wrist, with: .color(ink.line), lineWidth: hairline(f))
        }

        // The burning gas lights up the crown.
        let glow = heat(a)
        if glow > 0.02 {
            ctx.fill(Path(f.box(-hb + 2, crown - 2.4, hb - 2, crown)), with: .color(ink.warm.opacity(0.75 * glow)))
        }
    }

    // MARK: Head and valve gear

    private static func drawHead(_ ctx: GraphicsContext, _ f: EngineFrame, _ ink: Inks) {
        let line = hairline(f)

        // Cam cover, cut open.
        ctx.fill(f.place(coverOuter), with: .color(ink.cast))
        ctx.stroke(f.place(coverOuter), with: .color(ink.castEdge), lineWidth: line)
        ctx.fill(f.place(coverInner), with: .color(ink.hollow))
        ctx.stroke(f.place(coverInner), with: .color(ink.castEdge), lineWidth: line * 0.8)

        ctx.fill(f.place(manifolds), with: .color(ink.mid))
        ctx.stroke(f.place(manifolds), with: .color(ink.castEdge), lineWidth: line)
        ctx.fill(f.place(head), with: .color(ink.cast))
        ctx.stroke(f.place(head), with: .color(ink.castEdge), lineWidth: line)

        for path in [intakePort, exhaustPort] {
            ctx.fill(f.place(path), with: .color(ink.hollow))
            ctx.stroke(f.place(path), with: .color(ink.castEdge), lineWidth: line)
        }
        ctx.fill(f.place(chamber), with: .color(ink.hollow))
        ctx.fill(Path(f.box(-hb + 0.6, deck - 2, hb - 0.6, deck + 2)), with: .color(ink.hollow))
        ctx.stroke(f.place(chamber), with: .color(ink.castEdge), lineWidth: line)
    }

    private static func drawValveGear(_ ctx: GraphicsContext, _ f: EngineFrame, _ ink: Inks, angle a: Double) {
        for intake in [true, false] {
            let x = intake ? -seatX : seatX
            let lift = intake ? K.intakeLift(angle: a) : K.exhaustLift(angle: a)
            let tint = intake ? EngineDrawing.intakeColor : EngineDrawing.exhaustColor
            drawValve(ctx, f, ink, x: x, lift: lift, tint: tint)
            drawCam(ctx, f, ink, intake: intake, angle: a)
        }
        drawPlug(ctx, f, ink, angle: a)
    }

    /// One cam and the roller it presses on.
    private static func drawCam(_ ctx: GraphicsContext, _ f: EngineFrame, _ ink: Inks, intake: Bool, angle a: Double) {
        let x = intake ? -seatX : seatX
        let lift = intake ? K.intakeLift(angle: a) : K.exhaustLift(angle: a)
        let tint = intake ? EngineDrawing.intakeColor : EngineDrawing.exhaustColor
        let roller = f.place(disc(rollerRadius, x: x, y: rollerY - lift))
        ctx.fill(roller, with: .color(ink.light))
        ctx.stroke(roller, with: .color(ink.line), lineWidth: hairline(f))
        let cam = f.place(intake ? intakeCamPath : exhaustCamPath, x: x, y: camY, turn: a / 2 * .pi / 180)
        ctx.fill(cam, with: .linearGradient(Gradient(colors: [tint.mix(with: ink.light, by: 0.62), tint.mix(with: ink.mid, by: 0.35)]),
                                            startPoint: f.p(x - 14, camY + 14), endPoint: f.p(x + 14, camY - 14)))
        ctx.stroke(cam, with: .color(tint.mix(with: ink.line, by: 0.4)), lineWidth: hairline(f))
        ctx.fill(f.place(disc(4, x: x, y: camY)), with: .color(ink.light))
        ctx.stroke(f.place(disc(4, x: x, y: camY)), with: .color(ink.line), lineWidth: hairline(f))
    }

    private static func drawValve(_ ctx: GraphicsContext, _ f: EngineFrame, _ ink: Inks, x: Double, lift: Double, tint: Color) {
        let open = smooth(lift / 2)

        // Spring, squashed between the head and the retainer on the stem.
        let low = C.headTop + 1, high = retainer - lift
        var spring = Path()
        let turns = 5
        for k in 0...(2 * turns) {
            let point = CGPoint(x: x + (k % 2 == 0 ? -6.5 : 6.5), y: low + (high - low) * Double(k) / Double(2 * turns))
            if k == 0 { spring.move(to: point) } else { spring.addLine(to: point) }
        }

        let body = f.place(valve, x: x, y: chamberTop - lift)
        ctx.fill(body, with: .color(tint.mix(with: ink.dark, by: 0.55 * (1 - open))))
        ctx.stroke(f.place(spring), with: .color(ink.line.opacity(0.75)),
                   style: StrokeStyle(lineWidth: max(0.8, f.len(1.7)), lineCap: .round, lineJoin: .round))
        let cap = Path(roundedRect: f.box(x - 8.5, high, x + 8.5, high + 3), cornerRadius: f.len(1.2))
        ctx.fill(cap, with: .color(ink.dark))
        ctx.stroke(cap, with: .color(ink.line), lineWidth: hairline(f) * 0.8)
    }

    private static func drawPlug(_ ctx: GraphicsContext, _ f: EngineFrame, _ ink: Inks, angle a: Double) {
        let line = hairline(f)
        // Threaded body, hex, ceramic and terminal.
        ctx.fill(Path(f.box(-1, chamberTop - 3.5, 1, chamberTop)), with: .color(ink.line))
        ctx.fill(Path(f.box(-3.6, chamberTop - 0.5, 3.6, deck + 38)),
                 with: round(f.p(-3.6, 0), f.p(3.6, 0), light: ink.light, mid: ink.mid, dark: ink.dark))
        let hex = Path(roundedRect: f.box(-6, deck + 38, 6, deck + 46), cornerRadius: f.len(1))
        ctx.fill(hex, with: round(f.p(-6, 0), f.p(6, 0), light: ink.light, mid: ink.mid, dark: ink.dark))
        ctx.stroke(hex, with: .color(ink.line), lineWidth: line * 0.8)
        let ceramic = Path(roundedRect: f.box(-3.8, deck + 46, 3.8, deck + 59), cornerRadius: f.len(1.5))
        ctx.fill(ceramic, with: .color(ink.piston))
        ctx.stroke(ceramic, with: .color(ink.line), lineWidth: line * 0.8)
        ctx.fill(Path(roundedRect: f.box(-2, deck + 59, 2, deck + 63), cornerRadius: f.len(0.8)), with: .color(ink.line))
        // Side electrode.
        var hook = Path()
        hook.move(to: CGPoint(x: 3, y: chamberTop))
        hook.addLine(to: CGPoint(x: 3, y: chamberTop - 6))
        hook.addLine(to: CGPoint(x: -1, y: chamberTop - 6))
        ctx.stroke(f.place(hook), with: .color(ink.line), lineWidth: max(0.8, f.len(1.2)))

        // The spark, right at the top of the compression stroke.
        let k = 1 - abs(a - 362) / 10
        guard k > 0 else { return }
        let tip = CGPoint(x: 0, y: chamberTop - 4.5)
        var star = Path()
        for i in 0..<16 {
            let r = (i % 2 == 0 ? 15.0 : 4.0) * (0.5 + 0.5 * k)
            let t = Double(i) * .pi / 8 + 0.2
            let point = CGPoint(x: tip.x + r * cos(t), y: tip.y + r * sin(t) * 0.75)
            if i == 0 { star.move(to: point) } else { star.addLine(to: point) }
        }
        star.closeSubpath()
        ctx.fill(f.place(star), with: .color(ink.warm.opacity(0.95 * k)))
        ctx.fill(f.place(disc(3.6, x: tip.x, y: tip.y)), with: .color(ink.core.opacity(k)))
    }

    // MARK: Gas

    /// How brightly the gas is burning, 0 to 1.
    private static func heat(_ a: Double) -> Double {
        smooth((a - 360) / 10) * (1 - smooth((a - 392) / 135))
    }

    /// Fresh charge, warming as it's squeezed, a flame spreading from the
    /// spark plug, then grey exhaust. Every colour fades into the next.
    private static func drawGas(_ ctx: GraphicsContext, _ f: EngineFrame, _ ink: Inks,
                                angle a: Double, crown: Double, inPorts: Bool) {
        let volume = f.place(chamber.union(rect(-hb, crown - 1, hb, deck + 0.2)))
        let filled = smooth(a / 60)
        let squeezed = smooth((a - 190) / 165)
        let burnt = smooth((a - 360) / 30)

        if a < 400 {
            ctx.fill(volume, with: .color(ink.fresh.opacity(0.22 * filled * (1 - 0.7 * squeezed) * (1 - burnt))))
            ctx.fill(volume, with: .color(ink.warm.opacity(0.42 * squeezed * (1 - burnt))))
        }
        let spent = a < 360 ? 1 - filled : smooth((a - 410) / 110)
        if spent > 0 { ctx.fill(volume, with: .color(ink.spent.opacity(0.24 * spent))) }

        if inPorts {
            let inLift = K.intakeLift(angle: a) / K.maxValveLift
            let outLift = K.exhaustLift(angle: a) / K.maxValveLift
            ctx.fill(f.place(intakePort), with: .color(ink.fresh.opacity(0.16 + 0.12 * inLift)))
            ctx.fill(f.place(exhaustPort), with: .color(ink.spent.opacity(0.05 + 0.22 * outLift)))
        }

        let glow = heat(a)
        if a > 360, glow > 0.01 {
            var fire = ctx
            fire.clip(to: volume)
            let spread = smooth((a - 360) / 32)
            let reach = max(56, deck - crown + 34)
            let filledIn = smooth((a - 374) / 24)
            fire.fill(volume, with: .color(ink.flame.opacity(0.75 * glow * filledIn)))
            fire.fill(volume, with: .radialGradient(
                Gradient(stops: [
                    .init(color: ink.core.opacity(glow), location: 0),
                    .init(color: ink.core.opacity(0.9 * glow), location: 0.2),
                    .init(color: ink.bright.opacity(0.95 * glow), location: 0.46),
                    .init(color: ink.flame.opacity(0.9 * glow), location: 0.82),
                    .init(color: ink.flame.opacity(0), location: 1)
                ]),
                center: f.p(0, chamberTop - 4), startRadius: 0, endRadius: f.len(8 + reach * spread)
            ))
        }
        drawParticles(ctx, f, ink, angle: a, crown: crown, inPorts: inPorts)
    }

    private struct Mote {
        let x, v, side: Double
    }

    private static func motes(_ n: Int) -> [Mote] {
        (0..<n).map { i in
            let u = (Double(i) * 0.75488 + 0.13).truncatingRemainder(dividingBy: 1)
            let v = (Double(i) * 0.56984 + 0.37).truncatingRemainder(dividingBy: 1)
            return Mote(x: (u * 2 - 1) * 36, v: v, side: i % 2 == 0 ? 1 : -1)
        }
    }

    private static let fullMotes = motes(34)
    private static let smallMotes = motes(14)

    /// Specks that travel with the gas: in past the intake valve, squeezed
    /// together, then out past the exhaust valve.
    private static func drawParticles(_ ctx: GraphicsContext, _ f: EngineFrame, _ ink: Inks,
                                      angle a: Double, crown: Double, inPorts: Bool) {
        let travel = 45.0
        let warm = smooth((a - 200) / 150)
        let glow = heat(a)
        let radius = inPorts ? 1.9 : 2.3

        for mote in inPorts ? fullMotes : smallMotes {
            // The first gas in goes deepest; the gas nearest the valve leaves first.
            let entering = (a - 4 - 165 * mote.v) / travel
            let leaving = (a - 506 - 165 * (1 - mote.v)) / travel
            guard entering > 0, leaving < 1 else { continue }

            let wobble = 1.6 * sin(a * 0.05 + mote.v * 40)
            let room = chamberTop - 3 - (crown + 3)
            var spot = CGPoint(x: mote.x + wobble, y: crown + 3 + room * mote.v)
            // Near the chamber roof the space is narrower.
            if spot.y > deck { spot.x *= 0.88 }
            var alpha = 1.0

            if entering < 1 {
                (spot, alpha) = route(to: spot, t: entering, side: mote.side, s: -1, inPorts: inPorts,
                                      lift: K.intakeLift(angle: a))
            } else if leaving > 0 {
                (spot, alpha) = route(to: spot, t: 1 - leaving, side: mote.side, s: 1, inPorts: inPorts,
                                      lift: K.exhaustLift(angle: a))
            }

            let dot = f.place(disc(radius, x: spot.x, y: spot.y))
            if a < 360 {
                ctx.fill(dot, with: .color(ink.fresh.opacity(0.75 * alpha * (1 - warm))))
                ctx.fill(dot, with: .color(ink.warm.opacity(0.95 * alpha * warm)))
            } else {
                let ash = smooth((a - 420) / 90)
                ctx.fill(dot, with: .color(ink.warm.opacity(0.95 * (1 - smooth((a - 360) / 16)))))
                ctx.fill(dot, with: .color(ink.core.opacity(0.28 * glow)))
                ctx.fill(dot, with: .color(ink.spent.opacity(0.6 * ash * alpha)))
            }
        }
    }

    /// Where a speck is between the outside of a port (t = 0) and its place in
    /// the cylinder (t = 1), going around the edge of the open valve.
    private static func route(to spot: CGPoint, t: Double, side: Double, s: Double,
                              inPorts: Bool, lift: Double) -> (CGPoint, Double) {
        func mix(_ a: CGPoint, _ b: CGPoint, _ k: Double) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
        }
        let above = CGPoint(x: s * seatX + side * 8, y: chamberTop + 5)
        let edge = CGPoint(x: s * seatX + side * 14.5, y: chamberTop - max(1, lift * 0.6))
        if t < 0.45 {
            let k = t / 0.45
            guard inPorts else { return (mix(CGPoint(x: above.x, y: above.y + 6), above, k), k) }
            let outside = CGPoint(x: s * 71, y: deck + 29.5 + side * 4)
            let bend = CGPoint(x: s * (seatX + 6) + side * 5, y: deck + 32 + side * 2)
            return (mix(mix(outside, bend, k), mix(bend, above, k), k), smooth(k * 4))
        }
        if t < 0.6 { return (mix(above, edge, (t - 0.45) / 0.15), 1) }
        return (mix(edge, spot, smooth((t - 0.6) / 0.4)), 1)
    }

    // MARK: Port labels

    /// Names what goes in and what comes out, beside each port, with an arrow.
    /// Each one lights up while its valve is open and gas is moving.
    static func drawPortLabels(_ ctx: GraphicsContext, _ L: CylinderLayout, angle: Double, width: CGFloat) {
        for intake in [true, false] {
            let s: CGFloat = intake ? -1 : 1
            let flowing = (intake ? K.intakeLift(angle: angle) : K.exhaustLift(angle: angle)) > 0.4
            let color = !flowing ? Color.theme.mutedText : intake ? EngineDrawing.intakeColor : Color.theme.ink
            let edge: CGFloat = intake ? 0 : width

            let mouth = L.p(Double(s) * 73, deck + 29.5)
            let near = CGPoint(x: mouth.x + s * 5, y: mouth.y), far = CGPoint(x: edge - s * 2, y: mouth.y)
            let tail = intake ? far : near, tip = intake ? near : far
            var arrow = Path()
            arrow.move(to: tail)
            arrow.addLine(to: tip)
            arrow.move(to: CGPoint(x: tip.x - 5, y: tip.y - 4))
            arrow.addLine(to: tip)
            arrow.addLine(to: CGPoint(x: tip.x - 5, y: tip.y + 4))
            ctx.stroke(arrow, with: .color(color.opacity(flowing ? 1 : 0.55)),
                       style: StrokeStyle(lineWidth: flowing ? 2 : 1.5, lineCap: .round, lineJoin: .round))

            let base = L.p(0, deck + 45).y
            for (row, text) in (intake ? ["Air +", "fuel in"] : ["Exhaust", "out"]).enumerated() {
                EngineDrawing.label(ctx, text, at: CGPoint(x: edge, y: base - CGFloat(1 - row) * 14),
                                    anchor: intake ? .bottomLeading : .bottomTrailing,
                                    color: color, weight: flowing ? .bold : .medium)
            }
        }
    }

    // MARK: Inline four, seen from the side

    /// Four cylinders in one block, sharing a crankshaft and a camshaft. From
    /// the side the cranks swing towards and away from you, so each one shows
    /// only its up-and-down movement.
    struct InlineFour {
        static let pitch = 120.0
        private static let endWall = 248.0
        let frame: EngineFrame

        init(rect: CGRect) {
            let top = C.coverTop + 2, bottom = -C.crankcaseRadius - 2
            let scale = min(rect.width / 540, rect.height / (top - bottom))
            let used = (top - bottom) * scale
            frame = EngineFrame(origin: CGPoint(x: rect.midX - 3 * scale, y: rect.midY - used / 2 + top * scale),
                                scale: scale)
        }

        /// Distance of a cylinder (1 to 4) from the middle of the engine.
        static func centre(_ cylinder: Int) -> Double { (Double(cylinder) - 2.5) * pitch }

        fileprivate static let block: Path = {
            var holes = rect(-240, -60, 240, 48, r: 6)
            for i in 1...4 {
                holes = holes.union(rect(centre(i) - hb, 40, centre(i) + hb, deck + 1))
            }
            for i in 0...4 {
                // Walls that carry the crankshaft's main bearings.
                let x = (Double(i) - 2) * pitch
                holes = holes.subtracting(rect(x - 8, -20, x + 8, 60, r: 2))
            }
            return rect(-endWall, -C.crankcaseRadius, endWall, deck, r: 8)
                .union(rect(-endWall, deck - 20, endWall, deck))
                .subtracting(holes)
        }()

        fileprivate static let jackets: Path = {
            var p = Path()
            for i in 0...4 {
                let x = min(236, max(-236, (Double(i) - 2) * pitch))
                let half = i == 0 || i == 4 ? 4.0 : 7.0
                p.addPath(rect(x - half, 112, x + half, deck - 10, r: half))
            }
            return p
        }()
    }

    static func drawInlineFour(_ ctx: GraphicsContext, _ four: InlineFour, angle: Double) {
        let f = four.frame
        let ink = inks
        let line = hairline(f)
        let wall = 248.0
        func across(_ y: Double, _ r: Double) -> GraphicsContext.Shading {
            round(f.p(0, y + r), f.p(0, y - r), light: ink.piston, mid: ink.mid, dark: ink.dark)
        }
        func bar(_ x0: Double, _ x1: Double, y: Double, r: Double, corner: Double = 0) {
            let path = Path(roundedRect: f.box(x0, y - r, x1, y + r), cornerRadius: f.len(corner))
            ctx.fill(path, with: across(y, r))
            ctx.stroke(path, with: .color(ink.line), lineWidth: line * 0.8)
        }

        // Pulley and flywheel on the ends of the crankshaft.
        bar(-262, 262, y: 0, r: 8)
        bar(-264, -254, y: 0, r: 26, corner: 2)
        bar(256, 270, y: 0, r: 62, corner: 3)

        // Cam cover, head and the hollow inside the block.
        let cover = Path(roundedRect: f.box(-wall + 4, C.headTop - 8, wall - 4, C.coverTop), cornerRadius: f.len(14))
        let coverHollow = Path(roundedRect: f.box(-wall + 9, C.headTop - 8, wall - 9, C.coverTop - 5), cornerRadius: f.len(10))
        ctx.fill(cover, with: .color(ink.cast))
        ctx.stroke(cover, with: .color(ink.castEdge), lineWidth: line)
        ctx.fill(coverHollow, with: .color(ink.hollow))
        let headPath = Path(f.box(-wall, deck, wall, C.headTop))
        ctx.fill(headPath, with: .color(ink.cast))
        ctx.stroke(headPath, with: .color(ink.castEdge), lineWidth: line)
        ctx.fill(Path(f.box(-240, -60, 240, deck)), with: .color(ink.hollow))

        for i in 1...4 {
            let a = K.wrap720(angle - K.phaseOffset(cylinder: i))
            let c = f.shifted(x: InlineFour.centre(i))
            ctx.fill(c.place(chamber), with: .color(ink.hollow))
            ctx.fill(Path(c.box(-hb + 0.6, deck - 2, hb - 0.6, deck + 2)), with: .color(ink.hollow))
            ctx.stroke(c.place(chamber), with: .color(ink.castEdge), lineWidth: line)
            for s in [-1.0, 1.0] {
                // The port behind each valve, running away from you.
                let x = s * seatX
                let open = (s < 0 ? K.intakeLift(angle: a) : K.exhaustLift(angle: a)) / K.maxValveLift
                let pocket = Path(roundedRect: c.box(x - 11, chamberTop, x + 11, chamberTop + 22), cornerRadius: c.len(8))
                ctx.fill(pocket, with: .color(ink.hollow))
                ctx.fill(pocket, with: .color((s < 0 ? ink.fresh : ink.spent).opacity(0.1 + 0.25 * open)))
                ctx.stroke(pocket, with: .color(ink.castEdge), lineWidth: line * 0.8)
            }
            drawGas(ctx, c, ink, angle: a, crown: K.pinHeight(angle: a) + C.crownToPin, inPorts: false)
        }

        let block = f.place(InlineFour.block)
        ctx.fill(block, with: .color(ink.cast))
        ctx.stroke(block, with: .color(ink.castEdge), lineWidth: line)
        ctx.fill(f.place(InlineFour.jackets), with: .color(ink.jacket))
        ctx.stroke(f.place(InlineFour.jackets), with: .color(ink.castEdge), lineWidth: line * 0.8)
        for i in 0...4 {
            // Head gasket, on the metal between the bores.
            let x = (Double(i) - 2) * InlineFour.pitch, gap = InlineFour.pitch / 2 - hb
            ctx.fill(Path(f.box(max(-wall, x - gap), deck - 1.2, min(wall, x + gap), deck + 1.2)), with: .color(ink.line))
        }

        // Shafts running the length of the engine.
        bar(-wall, wall, y: 0, r: 11)
        bar(-wall + 9, wall - 9, y: camY, r: 5)

        for i in 1...4 {
            let a = K.wrap720(angle - K.phaseOffset(cylinder: i))
            let t = a * .pi / 180
            let mid = InlineFour.centre(i)
            let c = f.shifted(x: mid)
            let pin = K.pinHeight(angle: a)
            let throwY = K.crankRadius * cos(t)

            // Between the webs there's only the crank pin, not the shaft.
            ctx.fill(Path(c.box(-17, -13, 17, 13)), with: .color(ink.hollow))
            bar(mid - 20, mid + 20, y: throwY, r: 9)

            let shank = Path(roundedRect: c.box(-6.5, throwY, 6.5, pin), cornerRadius: 0)
            ctx.fill(shank, with: round(c.p(-6.5, 0), c.p(6.5, 0), light: ink.rodLight, mid: ink.rod, dark: ink.rodDark))
            let bigEnd = Path(roundedRect: c.box(-13, throwY - 14.5, 13, throwY + 14.5), cornerRadius: c.len(4))
            ctx.fill(bigEnd, with: round(c.p(0, throwY + 14.5), c.p(0, throwY - 14.5),
                                         light: ink.rodLight, mid: ink.rod, dark: ink.rodDark))

            // Crank webs: as tall as the turned casting looks from the side.
            let low = min(throwY - 16, webReach(t, sign: -1)), high = max(throwY + 16, webReach(t, sign: 1))
            for s in [-1.0, 1.0] {
                let shape = Path(roundedRect: c.box(min(s * 16, s * 29), low, max(s * 16, s * 29), high), cornerRadius: c.len(4))
                ctx.fill(shape, with: .linearGradient(Gradient(colors: [ink.light, ink.mid]),
                                                      startPoint: c.p(0, high), endPoint: c.p(0, low)))
                ctx.stroke(shape, with: .color(ink.dark), lineWidth: line)
            }

            drawPiston(ctx, c, ink, pin: pin, angle: a, showPin: false)

            for intake in [true, false] {
                let x = intake ? -seatX : seatX
                let lift = intake ? K.intakeLift(angle: a) : K.exhaustLift(angle: a)
                let tint = intake ? EngineDrawing.intakeColor : EngineDrawing.exhaustColor
                drawValve(ctx, c, ink, x: x, lift: lift, tint: tint)
                let roller = Path(roundedRect: c.box(x - 5, rollerY - rollerRadius - lift, x + 5, rollerY + rollerRadius - lift),
                                  cornerRadius: c.len(1))
                ctx.fill(roller, with: .color(ink.light))
                ctx.stroke(roller, with: .color(ink.line), lineWidth: line * 0.8)

                // The cam edge-on: its height is the turned outline's.
                let turn = a / 2 * .pi / 180
                let heights = (intake ? intakeCam : exhaustCam).map { $0.y * cos(turn) - $0.x * sin(turn) }
                let lobe = Path(roundedRect: c.box(x - 6.5, camY + (heights.min() ?? 0), x + 6.5, camY + (heights.max() ?? 0)),
                                cornerRadius: c.len(2))
                ctx.fill(lobe, with: .linearGradient(
                    Gradient(colors: [tint.mix(with: ink.light, by: 0.62), tint.mix(with: ink.mid, by: 0.35)]),
                    startPoint: c.p(0, camY + 16), endPoint: c.p(0, camY - 16)))
                ctx.stroke(lobe, with: .color(tint.mix(with: ink.line, by: 0.4)), lineWidth: line * 0.8)
            }
            drawPlug(ctx, c, ink, angle: a)
        }
    }

    /// Highest (sign 1) or lowest (-1) point of the counterweight's rim.
    private static func webReach(_ t: Double, sign: Double) -> Double {
        let rim = stride(from: 104.0, through: 256, by: 8).map { webRadius * cos(t + $0 * .pi / 180) }
        return (sign > 0 ? rim.max() : rim.min()) ?? 0
    }
}
