import SwiftUI
import RealityKit
import UIKit

/// A single-piston floating disc brake you can turn, zoom, take apart and watch working.
/// Every part is built in code, so there are no 3D asset files to ship.
struct BrakeAssembly3DFigure: View {
    var onInteract: () -> Void = {}

    @State private var mode: BrakeMode = .assembled
    @State private var spread: Double = 0
    @State private var yaw: Float = BrakeView.home.yaw
    @State private var pitch: Float = BrakeView.home.pitch
    @State private var zoom: Float = 1
    @State private var dragStart: (yaw: Float, pitch: Float)?
    @State private var zoomStart: Float?
    @State private var selection: BrakePartKey?
    @State private var showHub = false
    @State private var brakingPlaying = true
    @State private var scene = BrakeScene()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: AGSpacing.md) {
            BrakeModePicker(selection: mode, onSelect: setMode)
            viewport
            if mode == .braking { brakingControls } else { spreadControls }
            partChips
            info
        }
        .padding(AGSpacing.cardPadding)
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Color.agCard))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(Color.agBorder, lineWidth: 1))
    }

    // MARK: 3D view

    private var viewport: some View {
        RealityView { content in
            content.camera = .virtual
            scene.build(in: content)
            pushState()
        } update: { _ in
            pushState()
        }
        .frame(height: 300)
        .frame(maxWidth: .infinity)
        .clipped()
        .contentShape(Rectangle())
        .gesture(rotateGesture.simultaneously(with: zoomGesture))
        .simultaneousGesture(
            SpatialTapGesture().targetedToAnyEntity().onEnded { value in
                if let key = scene.partKey(for: value.entity) { select(key) }
            }
        )
        .onTapGesture(count: 2, perform: resetView)
        .overlay(alignment: .topTrailing) {
            Button(action: resetView) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.agMutedForeground)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.agMuted))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reset view")
        }
        .accessibilityElement()
        .accessibilityLabel("Disc brake, \(mode.title.lowercased())")
        .accessibilityValue(selection.map { "\($0.title) selected" } ?? "No part selected")
        .accessibilityAction(named: "Reset view", resetView)
    }

    private func pushState() {
        scene.target = BrakeScene.Target(
            spread: Float(spread), yaw: yaw, pitch: pitch, zoom: zoom,
            selection: selection, braking: mode == .braking,
            playing: brakingPlaying, showHub: showHub, reduceMotion: reduceMotion
        )
    }

    // MARK: Controls

    private var spreadControls: some View {
        HStack(spacing: AGSpacing.md) {
            Text("Together")
                .font(.quicksand(.medium, size: 12))
                .foregroundStyle(Color.agMutedForeground)
            Slider(value: Binding(get: { spread }, set: { newValue in
                spread = newValue
                mode = newValue > 0.02 ? .exploded : .assembled
                onInteract()
            }), in: 0...1)
            .tint(Color.agPrimary)
            .accessibilityLabel("Take apart")
            .accessibilityValue("\(Int(spread * 100)) percent")
            Text("Apart")
                .font(.quicksand(.medium, size: 12))
                .foregroundStyle(Color.agMutedForeground)
        }
        .frame(minHeight: 36)
    }

    private var brakingControls: some View {
        HStack(spacing: AGSpacing.md) {
            if !reduceMotion {
                Button {
                    brakingPlaying.toggle()
                    onInteract()
                } label: {
                    Image(systemName: brakingPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.theme.card)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Color.agPrimary))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(brakingPlaying ? "Pause" : "Play")
            }
            Text(reduceMotion ? "Shown with the brake pedal pressed"
                 : brakingPlaying ? "Pressing and letting go of the brake" : "Paused")
                .font(.quicksand(.semibold, size: 13))
                .foregroundStyle(Color.agForeground)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 36)
    }

    private var partChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(BrakePartKey.allCases.filter { $0 != .hub || showHub }) { key in
                    let selected = selection == key
                    Button { select(key) } label: {
                        HStack(spacing: 5) {
                            Circle().fill(key.color).frame(width: 8, height: 8)
                            Text(key.shortTitle)
                                .font(.quicksand(.semibold, size: 12))
                                .foregroundStyle(selected ? Color.agForeground : Color.agMutedForeground)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(selected ? Color.agPrimary15 : Color.agMuted))
                        .overlay(Capsule().stroke(selected ? Color.agPrimary : .clear, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(key.title)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Button {
                    showHub.toggle()
                    if !showHub, selection == .hub { selection = nil }
                    onInteract()
                } label: {
                    Label(showHub ? "Hide hub" : "Show hub", systemImage: showHub ? "eye.slash" : "eye")
                        .font(.quicksand(.semibold, size: 12))
                        .foregroundStyle(Color.agPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().stroke(Color.agPrimary30, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 1)
        }
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let key = selection {
                Text(key.title)
                    .font(.quicksand(.semibold, size: 15))
                    .foregroundStyle(Color.agForeground)
                Text(key.detail)
                    .font(.quicksand(.regular, size: 14))
                    .foregroundStyle(Color.agMutedForeground)
            } else {
                Text(mode.hint)
                    .font(.quicksand(.regular, size: 14))
                    .foregroundStyle(Color.agMutedForeground)
            }
        }
        .lineSpacing(3)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: 66, alignment: .topLeading)
    }

    // MARK: Interaction

    private var rotateGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if dragStart == nil { dragStart = (yaw, pitch); onInteract() }
                guard let start = dragStart else { return }
                yaw = start.yaw + Float(value.translation.width) * 0.012
                pitch = min(1.3, max(-0.7, start.pitch + Float(value.translation.height) * 0.008))
            }
            .onEnded { _ in dragStart = nil }
    }

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if zoomStart == nil { zoomStart = zoom; onInteract() }
                guard let start = zoomStart else { return }
                zoom = min(3, max(0.6, start * Float(value.magnification)))
            }
            .onEnded { _ in zoomStart = nil }
    }

    private func setMode(_ newMode: BrakeMode) {
        onInteract()
        mode = newMode
        spread = newMode == .exploded ? 1 : 0
        if newMode == .braking { brakingPlaying = true }
    }

    private func select(_ key: BrakePartKey) {
        onInteract()
        if selection == key {
            selection = nil
            look(at: .home)
        } else {
            selection = key
            look(at: key.view)
        }
    }

    private func resetView() {
        selection = nil
        look(at: .home)
    }

    /// Turns to a preset angle by the shortest way round.
    private func look(at view: BrakeView) {
        let turns = ((yaw - view.yaw) / (2 * .pi)).rounded()
        yaw = view.yaw + turns * 2 * .pi
        pitch = view.pitch
        zoom = view.zoom
    }
}

// MARK: - Modes and parts

private enum BrakeMode: CaseIterable {
    case assembled, exploded, braking

    var title: String {
        switch self {
        case .assembled: "Assembled"
        case .exploded: "Exploded"
        case .braking: "Braking"
        }
    }

    var hint: String {
        switch self {
        case .assembled:
            "Tap a part, or a name below, to see what it does."
        case .exploded:
            "Every part pulled apart in the order it fits together. Tap one to see what it does."
        case .braking:
            "Fluid pushes the piston and inner pad onto the disc. The caliper slides back on its pins and pulls the outer pad on too. The bracket never moves."
        }
    }
}

private struct BrakeModePicker: View {
    let selection: BrakeMode
    let onSelect: (BrakeMode) -> Void
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(BrakeMode.allCases, id: \.self) { mode in
                let selected = selection == mode
                Button {
                    withAnimation(.snappy(duration: 0.25)) { onSelect(mode) }
                } label: {
                    Text(mode.title)
                        .font(.quicksand(.semibold, size: 13))
                        .foregroundStyle(selected ? Color.agForeground : Color.agMutedForeground)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(Color.agCard)
                                    .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
                                    .matchedGeometryEffect(id: "selected", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.agMuted))
    }
}

/// A camera angle: turn around the vertical axis, tilt, and zoom.
private struct BrakeView {
    let yaw: Float
    let pitch: Float
    let zoom: Float

    static let home = BrakeView(yaw: -0.75, pitch: 0.28, zoom: 1)
}

private enum BrakePartKey: String, CaseIterable, Identifiable {
    case disc, pads, piston, caliper, bracket, pins, hose, bleeder, hub

    var id: String { rawValue }

    var title: String {
        switch self {
        case .disc: "Brake disc (rotor)"
        case .pads: "Brake pads"
        case .piston: "Caliper piston"
        case .caliper: "Caliper"
        case .bracket: "Caliper bracket"
        case .pins: "Guide pins"
        case .hose: "Brake hose"
        case .bleeder: "Bleeder screw"
        case .hub: "Wheel hub"
        }
    }

    var shortTitle: String {
        switch self {
        case .disc: "Disc"
        case .pads: "Pads"
        case .piston: "Piston"
        case .caliper: "Caliper"
        case .bracket: "Bracket"
        case .pins: "Guide pins"
        case .hose: "Hose"
        case .bleeder: "Bleeder"
        case .hub: "Hub"
        }
    }

    var detail: String {
        switch self {
        case .disc:
            "Bolted to the wheel, so it spins with it. The pads grip it to slow the car, turning speed into heat. The fins inside let air through to cool it."
        case .pads:
            "One each side of the disc. A steel backing plate carries a thick layer of rough friction material that grips the disc and slowly wears away."
        case .piston:
            "Sits in a round bore in the caliper. Brake fluid pushes it out, and it presses the inner pad onto the disc."
        case .caliper:
            "The clamp. When the piston pushes, the caliper slides the other way on its pins and its outer arm pulls the outer pad onto the disc too."
        case .bracket:
            "Bolted to the car and never moves. It holds the pads in place and carries the guide pins the caliper slides on."
        case .pins:
            "Two smooth pins the caliper slides along. Rubber boots keep dirt and water out so it never sticks."
        case .hose:
            "A flexible rubber pipe that brings brake fluid, under pressure from your pedal, into the caliper."
        case .bleeder:
            "A tiny valve on top of the caliper. Mechanics open it to let trapped air out of the fluid."
        case .hub:
            "Turns with the wheel on bearings. The disc sits between the hub and the wheel, held on by the wheel studs."
        }
    }

    var color: Color {
        switch self {
        case .disc: Color(red: 0.70, green: 0.72, blue: 0.75)
        case .pads: .agTerracotta
        case .piston: .agAccent
        case .caliper: .agPrimary
        case .bracket: .agMutedForeground
        case .pins: Color(red: 0.62, green: 0.64, blue: 0.68)
        case .hose: Color(red: 0.15, green: 0.15, blue: 0.17)
        case .bleeder: Color(red: 0.52, green: 0.54, blue: 0.58)
        case .hub: Color(red: 0.47, green: 0.50, blue: 0.55)
        }
    }

    /// The angle that shows this part best: inboard parts are seen from the car side.
    var view: BrakeView {
        switch self {
        case .disc: BrakeView(yaw: -1.05, pitch: 0.22, zoom: 1)
        case .pads: BrakeView(yaw: -0.3, pitch: 0.55, zoom: 1.7)
        case .piston: BrakeView(yaw: 1.15, pitch: 0.3, zoom: 2)
        case .caliper: BrakeView(yaw: 0.55, pitch: 0.35, zoom: 1.4)
        case .bracket: BrakeView(yaw: 0.95, pitch: 0.25, zoom: 1.3)
        case .pins: BrakeView(yaw: 0.85, pitch: 0.3, zoom: 1.8)
        case .hose: BrakeView(yaw: 1.05, pitch: 0.4, zoom: 1.6)
        case .bleeder: BrakeView(yaw: 0.35, pitch: 0.75, zoom: 2.2)
        case .hub: BrakeView(yaw: 1.35, pitch: 0.15, zoom: 1)
        }
    }
}

// MARK: - Scene

/// Builds the brake and animates it every frame. Coordinates are metres: the disc spins
/// about X, +X is the wheel (outboard) side, -X the car (inboard) side, and the caliper sits on top.
@MainActor
private final class BrakeScene {
    struct Target {
        var spread: Float = 0
        var yaw: Float = BrakeView.home.yaw
        var pitch: Float = BrakeView.home.pitch
        var zoom: Float = 1
        var selection: BrakePartKey?
        var braking = false
        var playing = false
        var showHub = false
        var reduceMotion = false
    }

    var target = Target()

    /// How a piece moves while braking.
    private enum Role { case fixed, spin, inboard, outboard }

    private struct Piece {
        let key: BrakePartKey
        let entity: Entity
        let role: Role
        /// Travel when fully taken apart.
        let offset: SIMD3<Float>
        /// Middle of the piece when assembled, used to aim the camera at it.
        let centre: SIMD3<Float>
    }

    private let root = Entity()
    private var pieces: [Piece] = []
    private var shownOpacity: [Float] = []
    private var beads: [Entity] = []
    private var hosePath: [SIMD3<Float>] = []
    private var subscription: EventSubscription?
    private var built = false

    // Animated state, eased towards `target` each frame.
    private var spread: Float = 0
    private var yaw = BrakeView.home.yaw
    private var pitch = BrakeView.home.pitch
    private var zoom: Float = 1
    private var focus = BrakeScene.focus(spread: 0)
    private var opacity: [BrakePartKey: Float] = [:]
    private var brakeBlend: Float = 0
    private var pressure: Float = 0
    private var cycle: Float = 0
    private var slowing: Float = 0
    private var spin: Float = 0

    /// Exaggerated so the movement is easy to see: how far the caliper slides out and the
    /// piston pulls back when the brake is released.
    private static let caliperTravel: Float = 0.006
    private static let pistonTravel: Float = 0.012
    private static let cycleLength: Float = 4.2

    func build(in content: RealityViewCameraContent) {
        guard !built else { return }
        built = true

        let camera = PerspectiveCamera()
        camera.camera.fieldOfViewInDegrees = 32
        camera.look(at: [0, 0, 0], from: [0, 0, 0.78], relativeTo: nil)
        content.add(camera)

        let lights: [(Float, SIMD3<Float>)] = [(4200, [0.6, 1.0, 1.0]), (1800, [-1.0, 0.2, 0.6]), (900, [0.2, -0.6, -1.0])]
        for (intensity, from) in lights {
            let light = DirectionalLight()
            light.light.intensity = intensity
            light.look(at: .zero, from: from, relativeTo: nil)
            content.add(light)
        }

        content.add(root)
        buildParts()
        shownOpacity = Array(repeating: 1, count: pieces.count)

        subscription = content.subscribe(to: SceneEvents.Update.self, on: nil, componentType: nil) { [weak self] event in
            let dt = Float(event.deltaTime)
            MainActor.assumeIsolated { self?.tick(dt) }
        }
    }

    func partKey(for entity: Entity) -> BrakePartKey? {
        var node: Entity? = entity
        while let current = node {
            if let key = BrakePartKey(rawValue: current.name) { return key }
            node = current.parent
        }
        return nil
    }

    // MARK: Animation

    private func tick(_ rawDelta: Float) {
        let dt = min(max(rawDelta, 0), 0.05)
        let snap = target.reduceMotion
        func ease(_ value: Float, _ goal: Float, _ rate: Float) -> Float {
            snap ? goal : value + (goal - value) * (1 - exp(-rate * dt))
        }

        spread = ease(spread, target.braking ? 0 : target.spread, 5)
        yaw = ease(yaw, target.yaw, 9)
        pitch = ease(pitch, target.pitch, 9)
        zoom = ease(zoom, target.zoom, 9)
        brakeBlend = ease(brakeBlend, target.braking ? 1 : 0, 6)

        if target.braking {
            if target.reduceMotion {
                pressure = 1
            } else if target.playing {
                cycle = (cycle + dt).truncatingRemainder(dividingBy: Self.cycleLength)
                pressure = Self.pressure(at: cycle)
                slowing += (pressure - slowing) * (1 - exp(-2.5 * dt))
                spin += dt * 6 * (1 - 0.92 * slowing)
            }
        } else {
            pressure = ease(pressure, 0, 6)
            slowing = 0
            cycle = 0
        }

        // Floating caliper: the piston and inner pad move one way, the caliper body and
        // outer pad the other. Assembled, everything sits clamped on the disc.
        let released = brakeBlend * (1 - pressure)
        let outboardShift = Self.caliperTravel * released
        let inboardShift = (Self.caliperTravel - Self.pistonTravel) * released

        for (index, piece) in pieces.enumerated() {
            piece.entity.isEnabled = piece.key != .hub || target.showHub
            var position = piece.offset * spread
            switch piece.role {
            case .fixed: break
            case .spin: piece.entity.orientation = simd_quatf(angle: spin, axis: [1, 0, 0])
            case .inboard: position.x += inboardShift
            case .outboard: position.x += outboardShift
            }
            piece.entity.position = position

            let goal: Float = target.selection == nil || target.selection == piece.key ? 1 : 0.12
            let shown = ease(opacity[piece.key] ?? 1, goal, 8)
            opacity[piece.key] = shown
            if abs(shown - shownOpacity[index]) > 0.002 {
                shownOpacity[index] = shown
                if shown > 0.995 {
                    piece.entity.components.remove(OpacityComponent.self)
                } else {
                    piece.entity.components.set(OpacityComponent(opacity: shown))
                }
            }
        }

        // A pulse of pressurised fluid runs down the hose into the caliper as the pedal goes down.
        let pulse = target.reduceMotion ? 1 : cycle / 0.75
        let pulseVisible = target.braking && !target.reduceMotion && pulse < 1
        for (i, bead) in beads.enumerated() {
            bead.isEnabled = pulseVisible
            guard pulseVisible else { continue }
            bead.position = point(alongHose: 1.05 - pulse * 1.1 + Float(i) * 0.07)
            let fade = min(1, (1 - pulse) * 4) * (1 - Float(i) * 0.25)
            bead.components.set(OpacityComponent(opacity: max(0, fade) * brakeBlend))
        }

        // Aim the camera: centre on the selected part, or on the whole assembly.
        var goalFocus = Self.focus(spread: spread)
        if let selected = target.selection {
            let matches = pieces.filter { $0.key == selected && $0.entity.isEnabled }
            if !matches.isEmpty {
                goalFocus = matches.map { $0.centre + $0.offset * spread }.reduce(.zero, +) / Float(matches.count)
            }
        }
        focus = snap ? goalFocus : focus + (goalFocus - focus) * (1 - exp(-6 * dt))

        let scale = (1 - 0.22 * spread) * zoom
        let turn = simd_quatf(angle: pitch, axis: [1, 0, 0]) * simd_quatf(angle: yaw, axis: [0, 1, 0])
        root.orientation = turn
        root.scale = [scale, scale, scale]
        root.position = -turn.act(focus) * scale
    }

    /// Centre of the whole assembly, which drifts as it comes apart.
    private static func focus(spread t: Float) -> SIMD3<Float> {
        SIMD3<Float>(-0.04, 0.032, 0) + SIMD3<Float>(-0.01, 0.075, 0) * t
    }

    /// One pedal press: push, hold, let go, pause.
    private static func pressure(at t: Float) -> Float {
        func smooth(_ x: Float) -> Float { let c = min(1, max(0, x)); return c * c * (3 - 2 * c) }
        if t < 0.6 { return smooth(t / 0.6) }
        if t < 2.8 { return 1 }
        if t < 3.3 { return 1 - smooth((t - 2.8) / 0.5) }
        return 0
    }

    private func point(alongHose u: Float) -> SIMD3<Float> {
        guard hosePath.count > 1 else { return .zero }
        let x = min(max(u, 0), 1) * Float(hosePath.count - 1)
        let i = min(Int(x), hosePath.count - 2)
        let f = x - Float(i)
        return hosePath[i] + (hosePath[i + 1] - hosePath[i]) * f
    }

    // MARK: Parts

    private func buildParts() {
        let m = Materials()

        // Brake disc: two friction rings joined by cooling vanes, plus the raised "hat"
        // that bolts to the hub, with a centre bore and five wheel-stud holes.
        let disc = Entity()
        if let ring = try? BrakeMesh.sector(inner: 0.075, outer: 0.14, thickness: 0.008) {
            for x: Float in [-0.009, 0.009] { disc.addChild(model(ring, m.disc, at: [x, 0, 0])) }
        }
        let vane = MeshResource.generateBox(size: [0.010, 0.058, 0.004])
        for i in 0..<36 {
            let a = Float(i) / 36 * 2 * .pi
            disc.addChild(model(vane, m.dark, at: [0, cos(a) * 0.1075, sin(a) * 0.1075],
                                rotation: simd_quatf(angle: a, axis: [1, 0, 0])))
        }
        disc.addChild(cylinderX(radius: 0.076, from: 0.009, to: 0.043, m.hat))
        disc.addChild(cylinderX(radius: 0.03, from: 0.043, to: 0.0445, m.dark))
        for i in 0..<5 {
            let a = Float(i) / 5 * 2 * .pi
            disc.addChild(cylinderX(radius: 0.0075, from: 0.043, to: 0.0445, y: cos(a) * 0.05, z: sin(a) * 0.05, m.dark))
        }
        add(.disc, disc, role: .spin, offset: .zero, centre: [0.01, 0, 0])

        // Wheel hub (optional): sits behind the disc hat, studs poke through the disc.
        let hub = Entity()
        hub.addChild(cylinderX(radius: 0.06, from: -0.004, to: 0.008, m.hub))
        hub.addChild(cylinderX(radius: 0.034, from: -0.065, to: -0.004, m.hub))
        hub.addChild(cylinderX(radius: 0.022, from: -0.075, to: -0.065, m.steel))
        hub.addChild(cylinderX(radius: 0.026, from: 0.008, to: 0.05, m.hub))
        for i in 0..<5 {
            let a = Float(i) / 5 * 2 * .pi
            hub.addChild(cylinderX(radius: 0.0042, from: 0.004, to: 0.062, y: cos(a) * 0.05, z: sin(a) * 0.05, m.steel))
        }
        add(.hub, hub, role: .spin, offset: [-0.13, 0, 0], centre: [-0.03, 0, 0])

        // Brake pads: curved to follow the disc. A thin dark steel backing plate carries a
        // thicker friction block that touches the disc. Small ears rest against the bracket.
        if let friction = try? BrakeMesh.sector(inner: 0.086, outer: 0.132, thickness: 0.010, from: -0.36, to: 0.36, segments: 24),
           let backing = try? BrakeMesh.sector(inner: 0.080, outer: 0.138, thickness: 0.004, from: -0.42, to: 0.42, segments: 24) {
            let ear = MeshResource.generateBox(size: [0.004, 0.010, 0.012], cornerRadius: 0.002)
            for side: Float in [-1, 1] {
                let pad = Entity()
                pad.addChild(model(friction, m.friction, at: [side * 0.018, 0, 0]))
                pad.addChild(model(backing, m.backing, at: [side * 0.025, 0, 0]))
                for z: Float in [-0.056, 0.056] { pad.addChild(model(ear, m.backing, at: [side * 0.025, 0.124, z])) }
                add(.pads, pad, role: side < 0 ? .inboard : .outboard,
                    offset: [side * 0.075, 0, 0], centre: [side * 0.022, 0.11, 0])
            }
        }

        // Piston: in the caliper bore, centred on the inner pad.
        let piston = Entity()
        piston.addChild(cylinderX(radius: 0.020, from: -0.057, to: -0.027, y: 0.109, m.piston))
        add(.piston, piston, role: .inboard, offset: [-0.115, 0, 0], centre: [-0.042, 0.109, 0])

        // Caliper: cast housing with the piston bore on the car side, a bridge over the disc
        // and a two-finger arm on the wheel side, plus ears for the guide pins.
        let caliper = Entity()
        caliper.addChild(box([0.037, 0.080, 0.100], radius: 0.010, at: [-0.0575, 0.109, 0], m.caliper))
        caliper.addChild(cylinderX(radius: 0.031, from: -0.086, to: -0.068, y: 0.109, m.caliper))
        if let rim = try? BrakeMesh.sector(inner: 0.0205, outer: 0.026, thickness: 0.002) {
            caliper.addChild(model(rim, m.dark, at: [-0.038, 0.109, 0]))
        }
        caliper.addChild(box([0.117, 0.020, 0.084], radius: 0.006, at: [-0.0175, 0.156, 0], m.caliper))
        caliper.addChild(box([0.014, 0.024, 0.084], radius: 0.005, at: [0.034, 0.150, 0], m.caliper))
        for z: Float in [-0.024, 0.024] {
            caliper.addChild(box([0.014, 0.062, 0.026], radius: 0.005, at: [0.034, 0.118, z], m.caliper))
        }
        for z: Float in [-0.064, 0.064] {
            caliper.addChild(box([0.012, 0.026, 0.040], radius: 0.005, at: [-0.078, 0.105, z], m.caliper))
        }
        let lifted: SIMD3<Float> = [-0.03, 0.15, 0]
        add(.caliper, caliper, role: .outboard, offset: lifted, centre: [-0.02, 0.125, 0])

        // Bleeder screw on top of the caliper.
        let bleeder = Entity()
        bleeder.addChild(cylinderY(radius: 0.0055, from: 0.166, to: 0.170, x: -0.064, z: -0.026, m.steel))
        bleeder.addChild(cylinderY(radius: 0.0035, from: 0.170, to: 0.179, x: -0.064, z: -0.026, m.steel))
        bleeder.addChild(cylinderY(radius: 0.005, from: 0.179, to: 0.183, x: -0.064, z: -0.026, m.rubber))
        add(.bleeder, bleeder, role: .outboard, offset: lifted, centre: [-0.064, 0.175, -0.026])

        // Brake hose: a fitting on the back of the housing and a short rubber hose towards the car.
        let hose = Entity()
        hose.addChild(cylinderX(radius: 0.0065, from: -0.086, to: -0.074, y: 0.140, z: 0.032, m.steel))
        hosePath = Self.bezier([-0.084, 0.140, 0.032], [-0.112, 0.140, 0.034],
                               [-0.128, 0.170, 0.044], [-0.134, 0.205, 0.050], samples: 20)
        if let tube = try? BrakeMesh.tube(hosePath, radius: 0.0045) {
            hose.addChild(model(tube, m.rubber, at: .zero))
        }
        if let end = hosePath.last {
            hose.addChild(model(.generateSphere(radius: 0.0045), m.rubber, at: end))
        }
        let bead = MeshResource.generateSphere(radius: 0.0058)
        for _ in 0..<3 {
            let b = model(bead, m.fluid, at: .zero)
            b.isEnabled = false
            hose.addChild(b)
            beads.append(b)
        }
        add(.hose, hose, role: .outboard, offset: lifted, centre: [-0.11, 0.17, 0.04])

        // Guide pins: smooth steel pins with black rubber boots. Fixed to the bracket;
        // the caliper ears slide along them.
        let pins = Entity()
        for z: Float in [-0.072, 0.072] {
            pins.addChild(cylinderX(radius: 0.005, from: -0.094, to: -0.040, y: 0.105, z: z, m.steel))
            pins.addChild(cylinderX(radius: 0.008, from: -0.092, to: -0.084, y: 0.105, z: z, m.steel))
            pins.addChild(cylinderX(radius: 0.0085, from: -0.066, to: -0.058, y: 0.105, z: z, m.rubber))
            pins.addChild(cylinderX(radius: 0.0098, from: -0.063, to: -0.061, y: 0.105, z: z, m.rubber))
        }
        add(.pins, pins, role: .fixed, offset: [-0.10, 0.15, 0], centre: [-0.066, 0.105, 0])

        // Caliper bracket: bolted to the car. Two uprights carry the pin bores, and arms
        // reach over the edge of the disc to hold both pads.
        let bracket = Entity()
        bracket.addChild(box([0.014, 0.016, 0.170], radius: 0.005, at: [-0.039, 0.048, 0], m.bracket))
        for z: Float in [-0.072, 0.072] {
            bracket.addChild(box([0.010, 0.106, 0.018], radius: 0.004, at: [-0.035, 0.092, z], m.bracket))
            bracket.addChild(box([0.074, 0.014, 0.018], radius: 0.004, at: [-0.003, 0.137, z], m.bracket))
            bracket.addChild(box([0.008, 0.030, 0.018], radius: 0.003, at: [0.033, 0.122, z], m.bracket))
            bracket.addChild(cylinderX(radius: 0.011, from: -0.058, to: -0.036, y: 0.105, z: z, m.bracket))
            bracket.addChild(cylinderX(radius: 0.007, from: -0.050, to: -0.046, y: 0.048, z: z * 0.85, m.dark))
        }
        add(.bracket, bracket, role: .fixed, offset: [-0.09, -0.13, 0], centre: [-0.01, 0.09, 0])
    }

    private func add(_ key: BrakePartKey, _ entity: Entity, role: Role, offset: SIMD3<Float>, centre: SIMD3<Float>) {
        entity.name = key.rawValue
        // Every visible piece can be tapped.
        func makeTappable(_ node: Entity) {
            if let model = node as? ModelEntity {
                model.generateCollisionShapes(recursive: false)
                model.components.set(InputTargetComponent())
            }
            node.children.forEach(makeTappable)
        }
        makeTappable(entity)
        root.addChild(entity)
        pieces.append(Piece(key: key, entity: entity, role: role, offset: offset, centre: centre))
    }

    // MARK: Building blocks

    private func model(_ mesh: MeshResource, _ material: PhysicallyBasedMaterial, at position: SIMD3<Float>,
                       rotation: simd_quatf = simd_quatf(angle: 0, axis: [1, 0, 0])) -> ModelEntity {
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.position = position
        entity.orientation = rotation
        return entity
    }

    private func box(_ size: SIMD3<Float>, radius: Float, at position: SIMD3<Float>, _ material: PhysicallyBasedMaterial) -> ModelEntity {
        model(.generateBox(size: size, cornerRadius: radius), material, at: position)
    }

    /// A cylinder lying along X, from `x0` to `x1`.
    private func cylinderX(radius: Float, from x0: Float, to x1: Float, y: Float = 0, z: Float = 0,
                           _ material: PhysicallyBasedMaterial) -> ModelEntity {
        model(.generateCylinder(height: x1 - x0, radius: radius), material, at: [(x0 + x1) / 2, y, z],
              rotation: simd_quatf(angle: -.pi / 2, axis: [0, 0, 1]))
    }

    /// A cylinder standing along Y, from `y0` to `y1`.
    private func cylinderY(radius: Float, from y0: Float, to y1: Float, x: Float, z: Float,
                           _ material: PhysicallyBasedMaterial) -> ModelEntity {
        model(.generateCylinder(height: y1 - y0, radius: radius), material, at: [x, (y0 + y1) / 2, z])
    }

    private static func bezier(_ p0: SIMD3<Float>, _ p1: SIMD3<Float>, _ p2: SIMD3<Float>, _ p3: SIMD3<Float>,
                               samples: Int) -> [SIMD3<Float>] {
        (0...samples).map { i in
            let t = Float(i) / Float(samples), u = 1 - t
            let a = u * u * u * p0 + 3 * u * u * t * p1
            let b = 3 * u * t * t * p2 + t * t * t * p3
            return a + b
        }
    }
}

// MARK: - Materials

@MainActor
private struct Materials {
    let disc = Materials.make(BrakePartKey.disc.color, roughness: 0.35)
    let hat = Materials.make(Color(red: 0.58, green: 0.60, blue: 0.64), roughness: 0.4)
    let dark = Materials.make(Color(red: 0.16, green: 0.17, blue: 0.20), roughness: 0.6)
    let friction = Materials.make(.agTerracotta, roughness: 0.85)
    let backing = Materials.make(Color(red: 0.28, green: 0.29, blue: 0.32), roughness: 0.45)
    let piston = Materials.make(.agAccent, roughness: 0.3)
    let caliper = Materials.make(.agPrimary, roughness: 0.55)
    let bracket = Materials.make(.agMutedForeground, roughness: 0.6)
    let steel = Materials.make(Color(red: 0.74, green: 0.76, blue: 0.80), roughness: 0.3)
    let rubber = Materials.make(Color(red: 0.12, green: 0.12, blue: 0.14), roughness: 0.9)
    let hub = Materials.make(BrakePartKey.hub.color, roughness: 0.5)
    let fluid = Materials.make(.agAccent, roughness: 0.4, glow: 0.8)

    static func make(_ color: Color, roughness: Float, glow: Float = 0) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(color))
        m.roughness = .init(floatLiteral: roughness)
        m.metallic = .init(floatLiteral: 0)
        m.faceCulling = .none
        if glow > 0 {
            m.emissiveColor = .init(color: UIColor(color))
            m.emissiveIntensity = glow
        }
        return m
    }
}

// MARK: - Custom meshes

private enum BrakeMesh {
    /// A flat ring, or part of one, whose axis is X. Angle 0 points up (+Y).
    /// Full rings make the disc faces; partial ones make the curved brake pads.
    static func sector(inner r0: Float, outer r1: Float, thickness h: Float,
                       from a0: Float = 0, to a1: Float = 2 * .pi, segments n: Int = 96) throws -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []

        func point(_ a: Float, _ r: Float, _ x: Float) -> SIMD3<Float> { [x, cos(a) * r, sin(a) * r] }
        func radial(_ a: Float) -> SIMD3<Float> { [0, cos(a), sin(a)] }
        func tangent(_ a: Float) -> SIMD3<Float> { [0, -sin(a), cos(a)] }

        func strip(_ make: (Float) -> (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)) {
            let start = UInt32(positions.count)
            for i in 0...n {
                let a = a0 + (a1 - a0) * Float(i) / Float(n)
                let (p0, p1, normal) = make(a)
                positions += [p0, p1]
                normals += [normal, normal]
            }
            for i in 0..<UInt32(n) {
                let a = start + i * 2
                indices += [a, a + 1, a + 2, a + 1, a + 3, a + 2]
            }
        }

        strip { a in (point(a, r0, h / 2), point(a, r1, h / 2), [1, 0, 0]) }
        strip { a in (point(a, r1, -h / 2), point(a, r0, -h / 2), [-1, 0, 0]) }
        strip { a in (point(a, r1, h / 2), point(a, r1, -h / 2), radial(a)) }
        strip { a in (point(a, r0, -h / 2), point(a, r0, h / 2), -radial(a)) }

        if a1 - a0 < 2 * .pi - 0.001 {
            func cap(_ a: Float, _ normal: SIMD3<Float>) {
                let s = UInt32(positions.count)
                positions += [point(a, r0, h / 2), point(a, r1, h / 2), point(a, r1, -h / 2), point(a, r0, -h / 2)]
                normals += Array(repeating: normal, count: 4)
                indices += [s, s + 1, s + 2, s, s + 2, s + 3]
            }
            cap(a0, -tangent(a0))
            cap(a1, tangent(a1))
        }

        var descriptor = MeshDescriptor(name: "sector")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.primitives = .triangles(indices)
        return try MeshResource.generate(from: [descriptor])
    }

    /// A round tube following a path of points: the brake hose.
    static func tube(_ path: [SIMD3<Float>], radius r: Float, sides k: Int = 14) throws -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        let count = path.count

        for (i, p) in path.enumerated() {
            let along = simd_normalize(path[min(i + 1, count - 1)] - path[max(i - 1, 0)])
            var reference: SIMD3<Float> = [0, 0, 1]
            if abs(simd_dot(along, reference)) > 0.9 { reference = [1, 0, 0] }
            let side = simd_normalize(simd_cross(along, reference))
            let up = simd_cross(along, side)
            for j in 0...k {
                let angle = Float(j) / Float(k) * 2 * .pi
                let direction = cos(angle) * side + sin(angle) * up
                positions.append(p + direction * r)
                normals.append(direction)
            }
        }
        let ring = UInt32(k + 1)
        for i in 0..<UInt32(count - 1) {
            for j in 0..<UInt32(k) {
                let a = i * ring + j, b = a + ring
                indices += [a, b, a + 1, a + 1, b, b + 1]
            }
        }

        var descriptor = MeshDescriptor(name: "tube")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.primitives = .triangles(indices)
        return try MeshResource.generate(from: [descriptor])
    }
}

#Preview {
    ScrollView {
        BrakeAssembly3DFigure().padding()
    }
    .background(Color.agBackground)
}
