import SwiftUI

/// Two cars drive over the same bump. One has only springs and keeps bouncing; the other
/// adds shock absorbers and settles almost at once. A graph underneath draws how far each
/// driver is thrown up and down, so the difference stays visible after the motion stops.
struct SuspensionComparisonFigure: View {
    var onInteract: () -> Void = {}

    @State private var start: Date?
    /// Whether to show the completed graph when nothing is running.
    @State private var finished = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: AGSpacing.md) {
            TimelineView(.animation(paused: start == nil)) { timeline in
                let elapsed = start.map { min(max(timeline.date.timeIntervalSince($0), 0), BumpRun.length) }
                    ?? (finished ? BumpRun.length : 0)
                Canvas { ctx, canvas in
                    let s = canvas.width / Self.size.width
                    ctx.scaleBy(x: s, y: s)
                    Self.draw(ctx, elapsed: elapsed)
                }
                .aspectRatio(Self.size.width / Self.size.height, contentMode: .fit)
                .onChange(of: elapsed) { _, value in
                    if value >= BumpRun.length, start != nil { start = nil; finished = true }
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Two cars driving over a bump")
            .accessibilityValue("With only springs, the car keeps bouncing up and down. With springs and shock absorbers, it settles almost straight away.")

            Button {
                finished = false
                start = .now
                onInteract()
            } label: {
                Label(start != nil ? "Driving…" : finished ? "Drive over it again" : "Drive over the bump", systemImage: "play.fill")
                    .font(.quicksand(.semibold, size: 15))
                    .foregroundStyle(Color.theme.card)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color.agPrimary.opacity(start != nil ? 0.6 : 1)))
            }
            .buttonStyle(.plain)
            .allowsHitTesting(start == nil)
        }
        .padding(AGSpacing.cardPadding)
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Color.agCard))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(Color.agBorder, lineWidth: 1))
        .onAppear {
            // Show the finished graph straight away when motion is reduced.
            if reduceMotion { finished = true }
        }
    }

    // MARK: Drawing

    private static let size = CGSize(width: 330, height: 390)
    private static let carX: CGFloat = 133
    private static let roads: [CGFloat] = [135, 297]       // height of each car's road

    private static func draw(_ ctx: GraphicsContext, elapsed: Double) {
        let ink = SuspensionArtwork.inks
        let done = elapsed >= BumpRun.length
        let spring = Text("Spring").foregroundStyle(ink.spring)
        let shock = Text("shock absorber").foregroundStyle(ink.shock)
        let plain = Color.agForeground

        drawLane(ctx, road: roads[0], run: .springOnly, shock: false, elapsed: elapsed,
                 title: Text("\(spring) \(Text("only").foregroundStyle(plain))"), result: done ? "Keeps bouncing" : nil)
        drawLane(ctx, road: roads[1], run: .withShock, shock: true, elapsed: elapsed,
                 title: Text("\(spring) \(Text("+").foregroundStyle(plain)) \(shock)"), result: done ? "Settles quickly" : nil)
        drawGraph(ctx, elapsed: elapsed)
    }

    private static func drawLane(_ ctx: GraphicsContext, road y: CGFloat, run: BumpRun, shock: Bool, elapsed: Double,
                                 title: Text, result: String?) {
        let ink = SuspensionArtwork.inks
        typealias Car = SuspensionArtwork.Car

        ctx.draw(title.font(.quicksand(.bold, size: 14)), at: CGPoint(x: 2, y: y - 134), anchor: .topLeading)
        if let result {
            ctx.draw(Text(result).font(.quicksand(.semibold, size: 13)).foregroundStyle(Color.agMutedForeground),
                     at: CGPoint(x: size.width - 2, y: y - 133.5), anchor: .topTrailing)
        }

        // Road, with the bump and the lane markings rolling past.
        var lane = ctx
        lane.clip(to: Path(roundedRect: CGRect(x: 0, y: y - 40, width: size.width, height: 50), cornerRadius: 5, style: .continuous))
        let bumpX = carX + Car.axle + CGFloat((BumpRun.arrives - elapsed) * BumpRun.speed)
        var surface = Path()
        surface.move(to: CGPoint(x: 0, y: y + 10))
        surface.addLine(to: CGPoint(x: 0, y: y))
        for x in stride(from: 0, through: size.width, by: 2) {
            surface.addLine(to: CGPoint(x: x, y: y - CGFloat(BumpRun.bump(Double(x - bumpX)))))
        }
        surface.addLine(to: CGPoint(x: size.width, y: y + 10))
        surface.closeSubpath()
        lane.fill(surface, with: .color(ink.road))
        let dash: CGFloat = 44
        let shift = CGFloat((elapsed * BumpRun.speed).truncatingRemainder(dividingBy: Double(dash)))
        for i in 0...9 {
            let x = CGFloat(i) * dash - shift
            lane.fill(Path(roundedRect: CGRect(x: x, y: y + 4.2, width: 20, height: 1.8), cornerRadius: 0.9), with: .color(ink.roadLine))
        }

        // The body rides on its two ends, so it can pitch as well as bounce.
        let frontWheel = CGFloat(run.wheel(at: elapsed)), rearWheel = CGFloat(run.wheel(at: elapsed - BumpRun.rearDelay))
        let front = CGFloat(run.body(at: elapsed)), rear = CGFloat(run.body(at: elapsed - BumpRun.rearDelay))
        let tilt = atan2(front - rear, 2 * Car.axle)
        let toRoad = CGAffineTransform(translationX: carX, y: y - (front + rear) / 2).rotated(by: -tilt)
        var body = ctx
        body.concatenate(toRoad)
        SuspensionArtwork.drawCarBody(body)

        for (side, lift) in [(CGFloat(1), frontWheel), (-1, rearWheel)] {
            let hub = CGPoint(x: carX + side * Car.axle, y: y - Car.wheelRadius - lift)
            let mount = CGPoint(x: side * Car.axle, y: Car.mount + 3).applying(toRoad)
            // The strut stands behind the wheel, on the side nearer the middle of the car.
            SuspensionArtwork.drawStrut(ctx, .init(bottom: hub, top: mount, radius: 10, wire: 2.8, turns: 3.5, seat: 19, sleeve: 34), shock: shock)
            SuspensionArtwork.drawWheel(ctx, at: hub, radius: Car.wheelRadius, turn: elapsed * BumpRun.speed / Double(Car.wheelRadius))
        }
    }

    private static func drawGraph(_ ctx: GraphicsContext, elapsed: Double) {
        let ink = SuspensionArtwork.inks
        let frame = CGRect(x: 2, y: 342, width: size.width - 4, height: 44)
        ctx.draw(Text("How much the driver bounces").font(.quicksand(.semibold, size: 12)).foregroundStyle(Color.agMutedForeground),
                 at: CGPoint(x: frame.minX, y: frame.minY - 20), anchor: .topLeading)
        var rest = Path()
        rest.move(to: CGPoint(x: frame.minX, y: frame.midY))
        rest.addLine(to: CGPoint(x: frame.maxX, y: frame.midY))
        ctx.stroke(rest, with: .color(Color.theme.borderStrong), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [2, 4]))

        guard elapsed > 0 else { return }
        for (run, color) in [(BumpRun.springOnly, ink.spring), (.withShock, ink.shock)] {
            var line = Path()
            var tip = CGPoint.zero
            for t in stride(from: 0, through: elapsed, by: 1.0 / 60) {
                tip = CGPoint(x: frame.minX + frame.width * CGFloat(t / BumpRun.length),
                              y: frame.midY - frame.height / 2 * CGFloat(run.driver(at: t) / BumpRun.peak))
                if t == 0 { line.move(to: tip) } else { line.addLine(to: tip) }
            }
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            if elapsed < BumpRun.length {
                ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 3.5, y: tip.y - 3.5, width: 7, height: 7)), with: .color(color))
            }
        }
    }
}

// MARK: - Physics

/// How one end of a car answers the bump: a weight on a spring, sampled at a fixed rate.
/// The back wheels meet the same bump a moment later. Heights are in points.
private struct BumpRun {
    static let length: Double = 5
    static let speed: Double = 190
    static let arrives: Double = 0.42           // seconds until the front wheels reach the bump
    static let rearDelay = Double(2 * SuspensionArtwork.Car.axle) / speed
    static let height: Double = 12
    static let halfWidth: Double = 24

    static let springOnly = BumpRun(damping: 0.035)
    static let withShock = BumpRun(damping: 0.5)
    /// Furthest either driver is thrown, with a little room to spare.
    static let peak = 1.05 * stride(from: 0, to: length, by: 0.02)
        .map { max(abs(springOnly.driver(at: $0)), abs(withShock.driver(at: $0))) }.max()!

    static func bump(_ distance: Double) -> Double {
        guard abs(distance) < halfWidth else { return 0 }
        let c = cos(.pi * distance / (2 * halfWidth))
        return height * c * c
    }

    private static let rate: Double = 480
    private let heights: [Double]

    /// `damping` is the share of critical damping: 0 bounces for ever, 1 never overshoots.
    private init(damping: Double) {
        let omega = 2 * Double.pi * 1.25, dt = 1 / Self.rate
        var y = 0.0, v = 0.0, last = 0.0
        heights = (0...Int(Self.length * Self.rate)).map { i in
            let wheel = Self.bump((Double(i) * dt - Self.arrives) * Self.speed)
            v += (-omega * omega * (y - wheel) - 2 * damping * omega * (v - (wheel - last) / dt)) * dt
            y += v * dt
            last = wheel
            return y
        }
    }

    func wheel(at t: Double) -> Double { Self.bump((t - Self.arrives) * Self.speed) }
    func body(at t: Double) -> Double { heights[min(heights.count - 1, max(0, Int(t * Self.rate)))] }
    /// The driver sits midway between the axles.
    func driver(at t: Double) -> Double { (body(at: t) + body(at: t - Self.rearDelay)) / 2 }
}

#Preview {
    SuspensionComparisonFigure().padding()
}
