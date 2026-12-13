import SwiftUI

// MARK: - Cylinder layout
//
// Maps engine geometry (millimetres, origin at the crank centre, y up) into a
// screen rect, so the drawing and the drag handle agree on where things are.

struct CylinderLayout {
    let rect: CGRect
    let showHead: Bool

    static let wall: Double = 12
    static let crownToPin: Double = 28
    static let skirtBelowPin: Double = 24
    static let gap: Double = 6
    static let headHeight: Double = 44
    static let webRadius: Double = 56

    var deck: Double { EngineKinematics.pinHeightTDC + Self.crownToPin + Self.gap }
    var headTop: Double { deck + Self.headHeight }
    private var top: Double { showHead ? headTop + 18 : deck + 6 }
    private var bottom: Double { -Self.webRadius - 4 }
    private var halfWidth: Double { showHead ? 70 : 62 }

    var scale: CGFloat {
        min(rect.width / (2 * halfWidth), rect.height / (top - bottom))
    }

    /// Screen position of the crank centre.
    var origin: CGPoint {
        let used = (top - bottom) * scale
        return CGPoint(x: rect.midX, y: rect.midY - used / 2 + top * scale)
    }

    func p(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: origin.x + x * scale, y: origin.y - y * scale)
    }

    func len(_ v: Double) -> CGFloat { v * scale }

    func box(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> CGRect {
        let a = p(x0, y1), b = p(x1, y0)
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }

    var crankHitRadius: CGFloat { len(Self.webRadius) + 10 }
}

// MARK: - Chart frame

struct ChartFrame {
    let rect: CGRect
    let x: ClosedRange<Double>
    let y: ClosedRange<Double>

    func point(_ xv: Double, _ yv: Double) -> CGPoint {
        CGPoint(
            x: rect.minX + (xv - x.lowerBound) / (x.upperBound - x.lowerBound) * rect.width,
            y: rect.maxY - (yv - y.lowerBound) / (y.upperBound - y.lowerBound) * rect.height
        )
    }

    func curve(from: Double, to: Double, step: Double = 2, _ fn: (Double) -> Double) -> Path {
        var path = Path()
        var t = from
        path.move(to: point(t, fn(t)))
        while t < to {
            t = min(to, t + step)
            path.addLine(to: point(t, fn(t)))
        }
        return path
    }
}

// MARK: - Drawing

enum EngineDrawing {
    private typealias K = EngineKinematics

    static var metal: Color { Color.theme.surfaceAlt }
    static var edge: Color { Color.theme.borderStrong }
    static var ink: Color { Color.theme.ink }
    static var intakeColor: Color { Color.theme.brand }
    static var exhaustColor: Color { Color.theme.secondary }

    // MARK: Cylinder

    static func drawCylinder(_ ctx: GraphicsContext, _ L: CylinderLayout, angle: Double) {
        let a = K.wrap720(angle)
        let pin = K.pinHeight(angle: a)
        let hb = K.bore / 2
        let w = CylinderLayout.wall
        let crown = pin + CylinderLayout.crownToPin
        let linerBottom = K.pinHeightBDC - CylinderLayout.skirtBelowPin + 6
        let cp = K.crankPin(angle: a)
        let centre = L.p(0, 0)
        let pinPoint = L.p(cp.x, cp.y)

        // Crank: counterweight opposite the crank pin, then the web arm.
        let t = a * .pi / 180
        let pinDir = atan2(-cos(t), sin(t))
        var weight = Path()
        weight.move(to: centre)
        weight.addArc(center: centre, radius: L.len(CylinderLayout.webRadius),
                      startAngle: .radians(pinDir + .pi - 1.05),
                      endAngle: .radians(pinDir + .pi + 1.05), clockwise: false)
        weight.closeSubpath()
        ctx.fill(weight, with: .color(ink.opacity(0.16)))
        ctx.stroke(weight, with: .color(edge), lineWidth: 1)

        var arm = Path()
        arm.move(to: centre)
        arm.addLine(to: pinPoint)
        ctx.stroke(arm, with: .color(ink.opacity(0.32)),
                   style: StrokeStyle(lineWidth: L.len(26), lineCap: .round))
        circle(ctx, at: centre, r: L.len(11), fill: Color.theme.card, stroke: edge)

        // Cylinder walls.
        for left in [true, false] {
            let r = left ? L.box(-hb - w, linerBottom, -hb, L.deck)
                         : L.box(hb, linerBottom, hb + w, L.deck)
            ctx.fill(Path(r), with: .color(metal))
            ctx.stroke(Path(r), with: .color(edge), lineWidth: 1)
        }

        if L.showHead {
            fillGas(ctx, Path(L.box(-hb, crown, hb, L.deck)), angle: a)
            drawHead(ctx, L, angle: a)
        }

        // Connecting rod (its top end disappears inside the piston).
        var rod = Path()
        rod.move(to: pinPoint)
        rod.addLine(to: L.p(0, pin))
        ctx.stroke(rod, with: .color(Color.theme.mutedText),
                   style: StrokeStyle(lineWidth: L.len(14), lineCap: .round))
        circle(ctx, at: pinPoint, r: L.len(8), fill: Color.theme.card, stroke: edge)

        // Piston with two rings and the wrist pin.
        let pistonRect = L.box(-hb + 1.5, pin - CylinderLayout.skirtBelowPin, hb - 1.5, crown)
        let piston = Path(roundedRect: pistonRect, cornerRadius: L.len(3))
        ctx.fill(piston, with: .color(Color.theme.card))
        ctx.stroke(piston, with: .color(ink.opacity(0.55)), lineWidth: 1.2)
        for k in 0..<2 {
            let y = crown - 6 - Double(k) * 6
            var ring = Path()
            ring.move(to: L.p(-hb + 1.5, y))
            ring.addLine(to: L.p(hb - 1.5, y))
            ctx.stroke(ring, with: .color(ink.opacity(0.35)), lineWidth: 1)
        }
        circle(ctx, at: L.p(0, pin), r: L.len(7), fill: metal, stroke: edge)
    }

    private static func drawHead(_ ctx: GraphicsContext, _ L: CylinderLayout, angle a: Double) {
        let hb = K.bore / 2
        let w = CylinderLayout.wall
        let deck = L.deck
        let top = L.headTop
        let seatX = K.bore * 0.25
        let seatHalf = 13.0
        let chamberTop = deck + 10

        let head = Path(L.box(-hb - w, deck, hb + w, top))
        ctx.fill(head, with: .color(metal))
        ctx.stroke(head, with: .color(edge), lineWidth: 1)

        // Combustion chamber.
        let chamber = Path(L.box(-hb, deck, hb, chamberTop))
        ctx.fill(chamber, with: .color(Color.theme.card))
        fillGas(ctx, chamber, angle: a)

        // Ports: fresh charge waiting on the left, exhaust leaving on the right.
        for intake in [true, false] {
            let s: Double = intake ? -1 : 1
            var port = Path()
            port.move(to: L.p(s * (seatX + seatHalf), chamberTop))
            port.addLine(to: L.p(s * (seatX - seatHalf), chamberTop))
            port.addLine(to: L.p(s * (hb + w), deck + 38))
            port.addLine(to: L.p(s * (hb + w), deck + 22))
            port.closeSubpath()
            ctx.fill(port, with: .color(Color.theme.card))
            let lift = intake ? K.intakeLift(angle: a) : K.exhaustLift(angle: a)
            let color = intake ? intakeColor : exhaustColor
            ctx.fill(port, with: .color(color.opacity(0.14 + 0.03 * lift)))
            ctx.stroke(port, with: .color(edge), lineWidth: 1)
        }

        // Valves.
        for intake in [true, false] {
            let x = intake ? -seatX : seatX
            let lift = intake ? K.intakeLift(angle: a) : K.exhaustLift(angle: a)
            let face = chamberTop - lift
            var valve = Path()
            valve.move(to: L.p(x - seatHalf, face))
            valve.addLine(to: L.p(x + seatHalf, face))
            valve.addLine(to: L.p(x + 3, face + 6))
            valve.addLine(to: L.p(x - 3, face + 6))
            valve.closeSubpath()
            let tint = intake ? intakeColor : exhaustColor
            ctx.fill(valve, with: .color(lift > 0.3 ? tint : ink.opacity(0.6)))

            var stem = Path()
            stem.move(to: L.p(x, face + 6))
            stem.addLine(to: L.p(x, top + 12 - lift))
            ctx.stroke(stem, with: .color(ink.opacity(0.6)), lineWidth: max(1.5, L.len(4)))
            let cap = Path(roundedRect: L.box(x - 8, top + 10 - lift, x + 8, top + 15 - lift),
                           cornerRadius: 1.5)
            ctx.fill(cap, with: .color(ink.opacity(0.6)))
        }

        // Spark plug and the spark itself just before TDC on the power stroke.
        let plug = Path(roundedRect: L.box(-4, chamberTop - 3, 4, top + 10), cornerRadius: 1.5)
        ctx.fill(plug, with: .color(ink.opacity(0.5)))
        let insulator = Path(roundedRect: L.box(-6.5, top + 2, 6.5, top + 16), cornerRadius: 2)
        ctx.fill(insulator, with: .color(Color.theme.card))
        ctx.stroke(insulator, with: .color(edge), lineWidth: 1)

        if a > 354, a < 378 {
            let k = 1 - abs(a - 362) / 16
            let tip = L.p(0, chamberTop - 5)
            circle(ctx, at: tip, r: L.len(6 + 14 * k), fill: Color.theme.accent.opacity(0.35 * k), stroke: nil)
            circle(ctx, at: tip, r: L.len(4), fill: Color.theme.accent, stroke: nil)
        }
    }

    /// Colours the gas by stroke: fresh charge, warming as it's squeezed,
    /// bright as it burns, grey as it leaves.
    static func fillGas(_ ctx: GraphicsContext, _ path: Path, angle a: Double) {
        switch EngineStroke(angle: a) {
        case .intake:
            ctx.fill(path, with: .color(intakeColor.opacity(0.2)))
        case .compression:
            let t = (a - 180) / 180
            ctx.fill(path, with: .color(intakeColor.opacity(0.2 * (1 - t))))
            ctx.fill(path, with: .color(Color.theme.accent.opacity(0.45 * t)))
        case .power:
            let t = (a - 360) / 180
            ctx.fill(path, with: .color(Color.theme.secondary.opacity(0.85 - 0.55 * t)))
            ctx.fill(path, with: .color(Color.theme.accent.opacity(0.35 * (1 - t))))
        case .exhaust:
            ctx.fill(path, with: .color(Color.theme.mutedText.opacity(0.22)))
        }
    }

    // MARK: Helpers

    static func circle(_ ctx: GraphicsContext, at c: CGPoint, r: CGFloat, fill: Color, stroke: Color?) {
        let path = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        ctx.fill(path, with: .color(fill))
        if let stroke { ctx.stroke(path, with: .color(stroke), lineWidth: 1) }
    }

    static func label(_ ctx: GraphicsContext, _ text: String, at point: CGPoint,
                      anchor: UnitPoint = .center, color: Color = Color.theme.mutedText,
                      weight: QuicksandWeight = .medium) {
        ctx.draw(Text(text).font(.quicksand(weight, size: 11)).foregroundStyle(color),
                 at: point, anchor: anchor)
    }

    static func line(_ ctx: GraphicsContext, _ a: CGPoint, _ b: CGPoint, color: Color,
                     width: CGFloat = 1, dash: [CGFloat] = []) {
        var path = Path()
        path.move(to: a)
        path.addLine(to: b)
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, dash: dash))
    }

    /// Faint stroke bands and names along a 0–720° x axis.
    static func strokeBands(_ ctx: GraphicsContext, _ f: ChartFrame, labelled: Bool = true, short: Bool = false) {
        for s in EngineStroke.allCases {
            let x0 = Double(s.rawValue) * 180
            let r = CGRect(x: f.point(x0, 0).x, y: f.rect.minY,
                           width: f.point(x0 + 180, 0).x - f.point(x0, 0).x, height: f.rect.height)
            if s.rawValue % 2 == 0 {
                ctx.fill(Path(r), with: .color(Color.theme.surfaceAlt.opacity(0.6)))
            }
            if labelled {
                label(ctx, short ? s.shortName : s.name, at: CGPoint(x: r.midX, y: f.rect.maxY + 9), anchor: .top)
            }
        }
    }

    static func playhead(_ ctx: GraphicsContext, _ f: ChartFrame, x: Double) {
        let top = f.point(x, f.y.upperBound), bottom = f.point(x, f.y.lowerBound)
        line(ctx, top, bottom, color: Color.theme.ink.opacity(0.45), width: 1, dash: [3, 3])
    }
}
