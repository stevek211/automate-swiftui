import SwiftUI

// MARK: - Cylinder layout
//
// Maps engine geometry (millimetres, origin at the crank centre, y up) onto the
// screen, so the drawing and the drag handle agree on where things are.

struct EngineFrame {
    /// Screen position of the crank centre.
    let origin: CGPoint
    let scale: CGFloat

    func p(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: origin.x + x * scale, y: origin.y - y * scale)
    }

    func len(_ v: Double) -> CGFloat { v * scale }

    func box(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> CGRect {
        let a = p(x0, y1), b = p(x1, y0)
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }

    /// Places a path drawn in millimetres (y up) on screen, optionally moved or
    /// turned (clockwise, in radians) first.
    func place(_ path: Path, x: Double = 0, y: Double = 0, turn: Double = 0) -> Path {
        path.applying(
            CGAffineTransform(rotationAngle: -turn)
                .concatenating(CGAffineTransform(translationX: x, y: y))
                .concatenating(CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: origin.x, ty: origin.y))
        )
    }

    func shifted(x: Double) -> EngineFrame {
        EngineFrame(origin: p(x, 0), scale: scale)
    }
}

struct CylinderLayout {
    let showHead: Bool
    let frame: EngineFrame

    static let crownToPin: Double = 32
    static let skirtBelowPin: Double = 26
    static let gap: Double = 6
    /// Half the width of the block, and the crankcase radius below it.
    static let blockHalf: Double = 62
    static let crankcaseRadius: Double = 66
    static let deck: Double = EngineKinematics.pinHeightTDC + crownToPin + gap
    static let headTop: Double = deck + 44
    static let coverTop: Double = deck + 107

    init(rect: CGRect, showHead: Bool) {
        self.showHead = showHead
        let top = showHead ? Self.coverTop + 2 : Self.deck + 4
        let bottom = showHead ? -Self.crankcaseRadius - 2 : -Self.crankcaseRadius - 12
        let half: Double = showHead ? 74 : 78
        let scale = min(rect.width / (2 * half), rect.height / (top - bottom))
        let used = (top - bottom) * scale
        frame = EngineFrame(origin: CGPoint(x: rect.midX, y: rect.midY - used / 2 + top * scale), scale: scale)
    }

    /// A whole cylinder placed by a figure that draws more around it.
    init(frame: EngineFrame) {
        showHead = true
        self.frame = frame
    }

    var origin: CGPoint { frame.origin }
    func p(_ x: Double, _ y: Double) -> CGPoint { frame.p(x, y) }
    func len(_ v: Double) -> CGFloat { frame.len(v) }

    var crankHitRadius: CGFloat { len(Self.crankcaseRadius) + 10 }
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
//
// Shared colours and chart helpers. The engine itself is drawn in
// EngineArtwork.swift.

enum EngineDrawing {
    static var edge: Color { Color.theme.borderStrong }
    static var intakeColor: Color { Color.theme.brand }
    static var exhaustColor: Color { Color.theme.secondary }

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
