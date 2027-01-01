import SwiftUI

// MARK: - Oil artwork
//
// Everything the oil lesson adds around the cylinder from EngineArtwork: the
// pan, pump, filter, pipes and the close-up of the oil film. Same millimetres
// and the same crank angle, so the oil and the metal stay in step.

enum OilArtwork {
    private typealias K = EngineKinematics
    private typealias C = CylinderLayout

    static let filterX = -135.0
    static let pumpY = -42.0
    private static let filterBottom = 0.0, filterTop = 70.0
    private static let panBottom = -108.0
    private static let fullLevel = -70.0
    private static let drainX = 38.0
    private static let bore = K.bore / 2
    private static let lens = CGPoint(x: 168, y: 150)
    private static let lensRadius = 52.0

    /// Fits the engine with its pan, leaving room above to pour and below to drain.
    static func frame(in size: CGSize) -> EngineFrame {
        let top = C.coverTop + 27, bottom = panBottom - 27
        let scale = min(size.width / 470, size.height / (top - bottom))
        return EngineFrame(origin: CGPoint(x: size.width / 2, y: size.height / 2 + (top + bottom) / 2 * scale), scale: scale)
    }

    // MARK: Colours

    private static var fresh: Color { Color.theme.accent.mix(with: Color.theme.card, by: 0.12) }
    private static var used: Color { Color.theme.accent.mix(with: Color.theme.ink, by: 0.5) }
    private static var grit: Color { Color.theme.ink.opacity(0.75) }
    private static var metal: Color { Color.theme.card.mix(with: Color.theme.mutedText, by: 0.14) }
    private static var shade: Color { Color.theme.card.mix(with: Color.theme.mutedText, by: 0.42) }
    private static var line: Color { Color.theme.mutedText.mix(with: Color.theme.ink, by: 0.35) }

    private static func oil(_ isOld: Bool) -> Color { isOld ? used : fresh }

    // MARK: Running engine

    static func drawRunning(_ ctx: GraphicsContext, _ f: EngineFrame, angle: Double, isOld: Bool) {
        let color = oil(isOld)
        drawPan(ctx, f, level: fullLevel, color: color, gritty: isOld)
        EngineArtwork.drawOpenCylinder(ctx, f, angle: angle)
        drawFlange(ctx, f)
        drawFilm(ctx, f, angle: angle, color: color)
        drawPipes(ctx, f, angle: angle, color: color)
        drawDrips(ctx, f, angle: angle, color: color)
        drawPump(ctx, f, angle: angle)
        drawFilter(ctx, f, color: color, gritty: isOld)
        drawLens(ctx, f, angle: angle, color: color, gritty: isOld)

        label(ctx, "Oil filter", f.p(filterX - 28, (filterBottom + filterTop) / 2), .trailing)
        label(ctx, "Pump", f.p(filterX - 24, pumpY), .trailing)
        label(ctx, "Oil pan", f.p(84, -84), .leading)
        label(ctx, "Oil film", f.p(lens.x, lens.y - lensRadius - 8), .top)
    }

    // MARK: Oil change

    static func drawChange(_ ctx: GraphicsContext, _ f: EngineFrame, progress: Double) {
        let step = OilChangeStep(progress: progress)
        let t = step.fraction(progress)
        let empty = panBottom + 3
        let level: Double = switch step {
        case .drain: fullLevel + (empty - fullLevel) * t
        case .filter: empty
        case .refill: empty + (fullLevel - empty) * t
        case .check: fullLevel
        }
        let isOld = step == .drain

        if step == .drain {
            drawStream(ctx, f, x: drainX, from: panBottom, to: panBottom - 27, width: 7 * (1 - 0.6 * t), color: used)
        }
        drawPan(ctx, f, level: level, color: oil(isOld), gritty: isOld)
        EngineArtwork.drawOpenCylinder(ctx, f, angle: 150)
        drawFlange(ctx, f)
        if step == .refill {
            drawStream(ctx, f, x: 0, from: C.coverTop + 27, to: C.coverTop, width: 7, color: fresh)
        }

        var quiet = ctx
        quiet.opacity = 0.25
        drawPipes(quiet, f, angle: 0, color: step == .drain || step == .filter ? used : fresh)
        drawPump(quiet, f, angle: 0)

        // The used filter slides away, then the new one slides in.
        var filter = ctx
        if step == .filter {
            let out = t < 0.5
            let away = out ? t * 2 : (1 - t) * 2
            filter.opacity = 1 - away
            filter.translateBy(x: -f.len(50) * away, y: 0)
            drawFilter(filter, f, color: out ? used : fresh, gritty: out)
        } else {
            drawFilter(filter, f, color: oil(isOld), gritty: isOld)
        }
        label(filter, "Oil filter", f.p(filterX - 28, (filterBottom + filterTop) / 2), .trailing)

        if step == .check {
            EngineDrawing.line(ctx, f.p(54, fullLevel), f.p(88, fullLevel), color: Color.agPrimary, width: 2)
            EngineDrawing.label(ctx, "Full", at: f.p(93, fullLevel), anchor: .leading, color: Color.agPrimary, weight: .bold)
        }
    }

    // MARK: Parts

    private static func label(_ ctx: GraphicsContext, _ text: String, _ point: CGPoint, _ anchor: UnitPoint) {
        EngineDrawing.label(ctx, text, at: point, anchor: anchor)
    }

    private static func box(_ f: EngineFrame, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, r: Double = 0) -> Path {
        Path(roundedRect: f.box(x0, y0, x1, y1), cornerRadius: f.len(r))
    }

    private static func steel(_ f: EngineFrame, _ x0: Double, _ x1: Double) -> GraphicsContext.Shading {
        .linearGradient(Gradient(colors: [shade, metal, shade]), startPoint: f.p(x0, 0), endPoint: f.p(x1, 0))
    }

    private static let pan: Path = {
        var p = Path()
        p.addLines([CGPoint(x: -72, y: EngineArtwork.sumpTop), CGPoint(x: -64, y: panBottom),
                    CGPoint(x: 64, y: panBottom), CGPoint(x: 72, y: EngineArtwork.sumpTop)])
        p.closeSubpath()
        return p
    }()

    private static func drawPan(_ ctx: GraphicsContext, _ f: EngineFrame, level: Double, color: Color, gritty: Bool) {
        let shape = f.place(pan)
        ctx.fill(shape, with: .color(metal.mix(with: Color.theme.card, by: 0.5)))
        var inside = ctx
        inside.clip(to: shape)
        inside.fill(Path(f.box(-80, panBottom, 80, level)), with: .linearGradient(
            Gradient(colors: [color.mix(with: Color.theme.card, by: 0.18), color]),
            startPoint: f.p(0, fullLevel), endPoint: f.p(0, panBottom)))
        if gritty {
            for i in 0..<16 {
                let u = (Double(i) * 0.75488 + 0.2).truncatingRemainder(dividingBy: 1)
                let v = (Double(i) * 0.56984 + 0.4).truncatingRemainder(dividingBy: 1)
                let y = panBottom + 5 + v * 28
                if y < level - 2 { speck(inside, f, x: -58 + u * 116, y: y) }
            }
        }
        ctx.stroke(shape, with: .color(line), lineWidth: 1)
        ctx.fill(box(f, drainX - 7, panBottom - 6, drainX + 7, panBottom, r: 1.5), with: .color(line))
    }

    /// The rim that bolts the pan to the block.
    private static func drawFlange(_ ctx: GraphicsContext, _ f: EngineFrame) {
        let y = EngineArtwork.sumpTop
        for s in [-1.0, 1.0] {
            let rim = box(f, min(s * 50, s * 80), y - 4, max(s * 50, s * 80), y + 4, r: 1.5)
            ctx.fill(rim, with: .color(metal))
            ctx.stroke(rim, with: .color(line), lineWidth: 1)
        }
    }

    private static func speck(_ ctx: GraphicsContext, _ f: EngineFrame, x: Double, y: Double, r: Double = 1.9) {
        ctx.fill(Path(ellipseIn: f.box(x - r, y - r, x + r, y + r)), with: .color(grit))
    }

    /// Pan to pump to filter, then into the cylinder wall and up to the camshafts.
    private static let pipes: [Path] = {
        func route(_ points: [CGPoint]) -> Path {
            var p = Path()
            p.move(to: points[0])
            for i in 1..<points.count - 1 { p.addArc(tangent1End: points[i], tangent2End: points[i + 1], radius: 14) }
            p.addLine(to: points[points.count - 1])
            return p
        }
        return [
            route([CGPoint(x: -62, y: -92), CGPoint(x: filterX, y: -92), CGPoint(x: filterX, y: filterBottom)]),
            route([CGPoint(x: filterX, y: filterTop), CGPoint(x: filterX, y: 94), CGPoint(x: -bore, y: 94)]),
            route([CGPoint(x: filterX, y: filterTop), CGPoint(x: filterX, y: 306), CGPoint(x: -50, y: 306)]),
        ]
    }()

    private static func drawPipes(_ ctx: GraphicsContext, _ f: EngineFrame, angle: Double, color: Color) {
        for pipe in pipes {
            ctx.stroke(f.place(pipe), with: .color(color), style: StrokeStyle(lineWidth: f.len(8), lineCap: .butt, lineJoin: .round))
        }
        // Pale dashes that travel with the oil.
        for pipe in pipes {
            ctx.stroke(f.place(pipe), with: .color(Color.theme.card.opacity(0.7)),
                       style: StrokeStyle(lineWidth: f.len(2.4), lineCap: .round,
                                          dash: [f.len(8), f.len(16)], dashPhase: -f.len(angle * 24 / 120)))
        }
    }

    /// The coat of oil on the cylinder walls, below the piston's rings.
    private static func drawFilm(_ ctx: GraphicsContext, _ f: EngineFrame, angle: Double, color: Color) {
        let rings = K.pinHeight(angle: angle) + C.crownToPin - 18
        for s in [-1.0, 1.0] {
            ctx.fill(Path(f.box(min(s * (bore - 2.5), s * (bore + 1)), 72, max(s * (bore - 2.5), s * (bore + 1)), rings)),
                     with: .color(color))
        }
    }

    /// Oil falling off the crankshaft, back into the pan.
    private static func drawDrips(_ ctx: GraphicsContext, _ f: EngineFrame, angle: Double, color: Color) {
        let drop = 62.0
        for (i, x) in [-46.0, 48, -28, 30].enumerated() {
            let t = (angle / 300 + Double(i) * 0.37).truncatingRemainder(dividingBy: 1)
            let fall = t < 0 ? t + 1 : t
            let y = fullLevel + drop * (1 - fall * fall)
            // Behind the crank until it clears the counterweight.
            guard y < -46 || abs(x) > 40 else { continue }
            ctx.fill(Path(ellipseIn: f.box(x - 2.2, y - 3.4, x + 2.2, y + 3.4)), with: .color(color))
        }
    }

    private static func drawPump(_ ctx: GraphicsContext, _ f: EngineFrame, angle: Double) {
        let r = 17.0
        let body = Path(ellipseIn: f.box(filterX - r, pumpY - r, filterX + r, pumpY + r))
        ctx.fill(body, with: .color(metal))
        ctx.stroke(body, with: .color(line), lineWidth: 1)
        for k in 0..<3 {
            let blade = Path(roundedRect: CGRect(x: -3.5, y: 0, width: 7, height: 12.5), cornerRadius: 3)
            ctx.fill(f.place(blade, x: filterX, y: pumpY, turn: (angle / 2 + Double(k) * 120) * .pi / 180), with: .color(line))
        }
    }

    private static func drawFilter(_ ctx: GraphicsContext, _ f: EngineFrame, color: Color, gritty: Bool) {
        let x0 = filterX - 22, x1 = filterX + 22
        let can = box(f, x0, filterBottom, x1, filterTop, r: 7)
        ctx.fill(can, with: steel(f, x0, x1))
        ctx.stroke(can, with: .color(line), lineWidth: 1)
        ctx.fill(box(f, x0 + 6, filterBottom + 12, x1 - 6, filterTop - 9, r: 2), with: .color(color.opacity(0.3)))
        for k in 0..<6 {
            let x = x0 + 9 + Double(k) * 5.2
            ctx.fill(Path(f.box(x - 1.4, filterBottom + 12, x + 1.4, filterTop - 9)), with: .color(color))
        }
        let base = box(f, x0 - 4, filterBottom - 3, x1 + 4, filterBottom + 5, r: 1.5)
        ctx.fill(base, with: .color(shade))
        ctx.stroke(base, with: .color(line), lineWidth: 1)
        if gritty {
            for (x, y) in [(-11.0, 20.0), (-4, 34), (6, 24), (11, 42), (-9, 50), (3, 54), (9, 16), (-1, 44)] {
                speck(ctx, f, x: filterX + x, y: filterBottom + y)
            }
        }
    }

    private static func drawStream(_ ctx: GraphicsContext, _ f: EngineFrame, x: Double, from: Double, to: Double, width: Double, color: Color) {
        ctx.fill(box(f, x - width / 2, to, x + width / 2, from, r: 2), with: .color(color))
    }

    // MARK: Close-up

    /// A magnified look at the piston's side, the oil and the cylinder wall. It
    /// rides along with the piston, so it's the wall that slides past.
    private static func drawLens(_ ctx: GraphicsContext, _ f: EngineFrame, angle: Double, color: Color, gritty: Bool) {
        let pin = K.pinHeight(angle: angle)
        let c = lens, r = lensRadius
        let spot = CGPoint(x: bore, y: pin)
        for s in [-1.0, 1.0] {
            EngineDrawing.line(ctx, f.p(spot.x, spot.y + s * 5), f.p(c.x - r * 0.5, c.y + s * r * 0.866), color: line.opacity(0.6), width: 0.8)
        }
        ctx.stroke(Path(ellipseIn: f.box(spot.x - 6, spot.y - 6, spot.x + 6, spot.y + 6)), with: .color(line), lineWidth: 1)

        let rim = Path(ellipseIn: f.box(c.x - r, c.y - r, c.x + r, c.y + r))
        var glass = ctx
        glass.clip(to: rim)
        glass.fill(rim, with: .color(metal))
        let left = c.x - 10, right = c.x + 12
        glass.fill(Path(f.box(c.x - r, c.y - r, left, c.y + r)), with: .linearGradient(
            Gradient(colors: [metal, shade]), startPoint: f.p(c.x - r, 0), endPoint: f.p(left, 0)))
        glass.fill(Path(f.box(left, c.y - r, right, c.y + r)), with: .color(color))

        // Marks on the wall, magnified four times.
        let slide = (pin * 4).truncatingRemainder(dividingBy: 18)
        for k in -4...4 {
            let y = c.y + Double(k) * 18 - slide
            EngineDrawing.line(glass, f.p(right + 7, y), f.p(c.x + r, y + 9), color: shade, width: 1)
        }
        for x in [left, right] {
            EngineDrawing.line(glass, f.p(x, c.y - r), f.p(x, c.y + r), color: line, width: 1)
        }
        if gritty {
            for (x, y) in [(-4.0, 34.0), (5, 18), (-3, 3), (7, -12), (0, -26), (6, -40)] { speck(glass, f, x: c.x + x, y: c.y + y, r: 2.4) }
        }

        // Which way the piston is moving.
        let up = K.pinHeight(angle: angle + 1) > pin
        let tip = c.y + (up ? 20 : -20), tail = c.y - (up ? 20 : -20), back = up ? -8.0 : 8
        var arrow = Path()
        arrow.move(to: CGPoint(x: c.x - 29, y: tail))
        arrow.addLine(to: CGPoint(x: c.x - 29, y: tip))
        arrow.move(to: CGPoint(x: c.x - 35, y: tip + back))
        arrow.addLine(to: CGPoint(x: c.x - 29, y: tip))
        arrow.addLine(to: CGPoint(x: c.x - 23, y: tip + back))
        glass.stroke(f.place(arrow), with: .color(Color.theme.ink), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        ctx.stroke(rim, with: .color(line), lineWidth: 1.4)
    }
}

// MARK: - Steps

enum OilChangeStep: Int, CaseIterable {
    case drain, filter, refill, check

    var title: String {
        switch self {
        case .drain: "Drain used oil"
        case .filter: "Swap the filter"
        case .refill: "Add fresh oil"
        case .check: "Check the level"
        }
    }

    /// Where the step ends, as a share of the whole job.
    private var end: Double {
        switch self {
        case .drain: 0.32
        case .filter: 0.54
        case .refill: 0.84
        case .check: 1
        }
    }

    private var start: Double { OilChangeStep(rawValue: rawValue - 1)?.end ?? 0 }

    init(progress: Double) {
        self = Self.allCases.first { progress < $0.end } ?? .check
    }

    /// How far through this step the job is, 0 to 1.
    func fraction(_ progress: Double) -> Double {
        min(max((progress - start) / (end - start), 0), 1)
    }
}
