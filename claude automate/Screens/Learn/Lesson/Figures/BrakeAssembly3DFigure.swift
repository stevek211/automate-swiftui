import SwiftUI
import RealityKit
import UIKit

/// A single-piston floating disc brake you can turn, zoom, take apart and watch working.
/// The cast parts come from BrakeParts.bin (see `BrakePartsFile`), the pads from BrakePads.bin.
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
    @State private var visible = false         // on screen, so the model should move
    @State private var near = false            // close enough to the screen to keep the 3D view loaded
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
        ZStack {
            // Only keep the 3D view alive while it is on or near the screen, so nothing renders while the
            // learner reads elsewhere in the lesson.
            if near {
                RealityView { content in
                    content.camera = .virtual
                    content.renderingEffects.antialiasing = .multisample4X
                    pushState()
                    await scene.attach(to: content)
                } update: { _ in
                    pushState()
                } placeholder: {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .onDisappear { scene.detach() }
                .gesture(rotateGesture.simultaneously(with: zoomGesture))
                .simultaneousGesture(
                    SpatialTapGesture().targetedToAnyEntity().onEnded { value in
                        if let key = scene.partKey(for: value.entity) { select(key) }
                    }
                )
                .onTapGesture(count: 2, perform: resetView)
            }
        }
        .frame(height: 300)
        .frame(maxWidth: .infinity)
        .clipped()
        .contentShape(Rectangle())
        .trackNearScreen($near)
        .onScrollVisibilityChange(threshold: 0.02) { visible = $0 }
        .onDisappear { visible = false }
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
        case .disc: "Brake Rotor"
        case .pads: "Brake Pads"
        case .piston: "Piston"
        case .caliper: "Brake Caliper"
        case .bracket: "Mounting Bracket"
        case .pins: "Guide pins"
        case .hose: "Brake Hose"
        case .bleeder: "Bleeder Valve"
        case .hub: "Wheel Hub"
        }
    }

    var detail: String {
        switch self {
        case .disc:
            "Spins with your wheel. The brake pads squeeze it to slow your car down."
        case .pads:
            "Sit on either side of the disc and squeeze against it to create friction. They gradually wear down with use."
        case .piston:
            "Uses pressure from brake fluid to push the inner brake pad against the disc."
        case .caliper:
            "Works like a clamp, squeezing both brake pads against the disc to slow the wheel."
        case .bracket:
            "Holds the brake pads in place and supports the caliper as it moves."
        case .pins:
            "Allow the caliper to slide back and forth so both pads can squeeze the disc evenly."
        case .hose:
            "Carries brake fluid to the caliper when you press the brake pedal."
        case .bleeder:
            "A small valve that allows mechanics to remove trapped air from the brake system."
        case .hub:
            "Connects the wheel and brake disc to the car, allowing them to spin together."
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

        func setCastsShadow(_ casts: Bool) {
            func apply(_ node: Entity) {
                if node is ModelEntity { node.components.set(DynamicLightShadowComponent(castsShadow: casts)) }
                node.children.forEach(apply)
            }
            apply(entity)
        }
    }

    private let root = Entity()
    private var pieces: [Piece] = []
    private var shownOpacity: [Float] = []
    private var beads: [Entity] = []
    private var hosePath: [SIMD3<Float>] = []
    private var subscription: EventSubscription?
    /// Camera and lights.
    private var fixtures: [Entity] = []
    private var building: Task<Void, Never>?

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

    /// Adds the brake to a RealityView. The parts are built once and simply re-attached when
    /// the view comes back on screen.
    func attach(to content: RealityViewCameraContent) async {
        // A task of its own, so scrolling away mid-load can't leave the brake half built.
        let work = building ?? Task { await build() }
        building = work
        await work.value
        fixtures.forEach { content.add($0) }
        content.add(root)
        subscription?.cancel()
        subscription = content.subscribe(to: SceneEvents.Update.self, on: nil, componentType: nil) { [weak self] event in
            let dt = Float(event.deltaTime)
            MainActor.assumeIsolated { self?.tick(dt) }
        }
    }

    func detach() {
        subscription?.cancel()
        subscription = nil
    }

    private func build() async {
        let camera = PerspectiveCamera()
        camera.camera.fieldOfViewInDegrees = 26
        camera.look(at: [0, 0, 0], from: [0, 0, 0.97], relativeTo: nil)
        await buildParts()
        fixtures = [camera] + (await StudioLighting.make(for: root, radius: 0.2))
        shownOpacity = Array(repeating: 1, count: pieces.count)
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
                // A faded part shouldn't throw a solid shadow on the one being shown.
                piece.setCastsShadow(shown > 0.6)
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

        let scale = (1 - 0.24 * spread) * zoom
        let turn = simd_quatf(angle: pitch, axis: [1, 0, 0]) * simd_quatf(angle: yaw, axis: [0, 1, 0])
        root.orientation = turn
        root.scale = [scale, scale, scale]
        root.position = -turn.act(focus) * scale
    }

    /// Centre of the whole assembly, which drifts as it comes apart.
    private static func focus(spread t: Float) -> SIMD3<Float> {
        SIMD3<Float>(-0.035, 0.028, 0) + SIMD3<Float>(-0.025, 0.062, 0) * t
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

    private func buildParts() async {
        let m = BrakeMaterials()
        guard let file = await BrakePartsFile.load() else { return }

        /// One part made from sculpted meshes, each with its own finish.
        func sculpted(_ parts: [(name: String, material: RealityKit.Material)]) async -> Entity {
            let entity = Entity()
            for part in parts {
                if let mesh = await file.mesh(part.name) {
                    entity.addChild(ModelEntity(mesh: mesh, materials: [part.material]))
                }
            }
            return entity
        }

        // Brake disc: two machined friction rings joined by swept cooling vanes, plus the
        // hollow "hat" that bolts to the hub.
        let disc = await sculpted([("rings", m.disc), ("vanes", m.vanes), ("hat", m.hat)])
        add(.disc, disc, role: .spin, offset: .zero, centre: [0.01, 0, 0], taps: [
            Self.drum(radius: 0.140, from: -0.013, to: 0.013),
            Self.drum(radius: 0.074, from: 0.013, to: 0.044),
        ])

        // Wheel hub (optional): sits inside the hat, with studs poking out through the disc.
        let hub = await sculpted([("hub", m.hub), ("studs", m.steel)])
        add(.hub, hub, role: .spin, offset: [-0.13, 0, 0], centre: [-0.03, 0, 0], taps: [
            Self.drum(radius: 0.062, from: 0.020, to: 0.036),
            Self.drum(radius: 0.036, from: -0.062, to: 0.052),
        ])

        // Brake pads: real pad shapes, taken from a CAD model. A dark steel backing plate
        // carries a thicker friction block that touches the disc.
        if let pads = BrakeMesh.pads() {
            for (index, side) in [Float(-1), 1].enumerated() {
                let pad = Entity()
                pad.addChild(ModelEntity(mesh: pads[index].friction, materials: [m.friction]))
                pad.addChild(ModelEntity(mesh: pads[index].backing, materials: [m.backing]))
                add(.pads, pad, role: side < 0 ? .inboard : .outboard,
                    offset: [side * 0.075, 0, 0], centre: [side * 0.022, 0.11, 0],
                    taps: [Self.block([0.014, 0.041, 0.092], at: [side * 0.020, 0.109, 0])])
            }
        }

        // Piston: a hollow cup in the caliper bore, centred on the inner pad.
        let piston = await sculpted([("piston", m.piston)])
        add(.piston, piston, role: .inboard, offset: [-0.120, 0.012, 0], centre: [-0.043, 0.109, 0],
            taps: [Self.block([0.032, 0.040, 0.040], at: [-0.043, 0.109, 0])])

        // Caliper: one casting. The piston bore is on the car side, a curved bridge reaches
        // over the disc, and two fingers grip the outer pad. Lugs ride on the guide pins.
        let lifted: SIMD3<Float> = [-0.03, 0.135, 0]
        let caliper = await sculpted([("caliper", m.caliper)])
        add(.caliper, caliper, role: .outboard, offset: lifted, centre: [-0.02, 0.125, 0], taps: [
            Self.block([0.045, 0.066, 0.078], at: [-0.062, 0.115, 0]),
            Self.block([0.120, 0.014, 0.084], at: [-0.016, 0.151, 0]),
            Self.block([0.015, 0.062, 0.026], at: [0.037, 0.117, -0.026]),
            Self.block([0.015, 0.062, 0.026], at: [0.037, 0.117, 0.026]),
            Self.block([0.012, 0.021, 0.156], at: [-0.079, 0.105, 0]),
        ])

        // Bleeder screw on top of the caliper, with its rubber cap.
        let bleeder = await sculpted([("bleeder", m.steel), ("bleedercap", m.rubber)])
        add(.bleeder, bleeder, role: .outboard, offset: lifted, centre: [-0.064, 0.175, -0.026],
            taps: [Self.block([0.016, 0.022, 0.016], at: [-0.064, 0.174, -0.026])])

        // Brake hose: a fitting on the back of the housing and a short rubber hose towards the car.
        let hose = await sculpted([("fitting", m.steel)])
        hosePath = Self.bezier([-0.098, 0.137, 0.028], [-0.128, 0.137, 0.030],
                               [-0.140, 0.168, 0.042], [-0.142, 0.203, 0.050], samples: 32)
        if let tube = try? BrakeMesh.tube(hosePath, radius: 0.0046) {
            hose.addChild(ModelEntity(mesh: tube, materials: [m.hoseRubber]))
        }
        if let end = hosePath.last {
            hose.addChild(model(.generateSphere(radius: 0.0046), m.hoseRubber, at: end))
        }
        let bead = MeshResource.generateSphere(radius: 0.0060)
        for _ in 0..<3 {
            let b = model(bead, m.fluid, at: .zero)
            b.isEnabled = false
            hose.addChild(b)
            beads.append(b)
        }
        add(.hose, hose, role: .outboard, offset: lifted, centre: [-0.115, 0.17, 0.04], taps: [
            Self.block([0.050, 0.030, 0.024], at: [-0.112, 0.143, 0.030]),
            Self.block([0.020, 0.052, 0.024], at: [-0.138, 0.180, 0.044]),
        ])

        // Guide pins: steel bolts with ribbed rubber boots. Fixed to the bracket; the
        // caliper's lugs slide along them.
        let pins = await sculpted([("pins", m.steel), ("boots", m.rubber)])
        add(.pins, pins, role: .fixed, offset: [-0.10, 0.135, 0], centre: [-0.066, 0.105, 0],
            taps: [-0.068, 0.068].map { Self.block([0.052, 0.020, 0.020], at: [-0.068, 0.105, $0]) })

        // Caliper bracket: bolted to the car. Arms reach over the edge of the disc, slots
        // hold both pads, and bores carry the guide pins.
        let bracket = await sculpted([("bracket", m.bracket)])
        add(.bracket, bracket, role: .fixed, offset: [-0.165, -0.105, 0], centre: [-0.01, 0.09, 0],
            taps: [Self.block([0.014, 0.024, 0.130], at: [-0.040, 0.052, 0])] + [Float(-1), 1].flatMap { side in [
                Self.block([0.030, 0.100, 0.030], at: [-0.031, 0.090, side * 0.063]),
                Self.block([0.084, 0.020, 0.030], at: [-0.005, 0.138, side * 0.063]),
                Self.block([0.020, 0.036, 0.030], at: [0.026, 0.116, side * 0.063]),
            ] })
    }

    /// Adds a part. `taps` are the simple shapes that make it selectable: they follow the
    /// solid metal, so parts seen through an opening can still be tapped.
    private func add(_ key: BrakePartKey, _ entity: Entity, role: Role, offset: SIMD3<Float>,
                     centre: SIMD3<Float>, taps: [ShapeResource]) {
        entity.name = key.rawValue
        entity.components.set(CollisionComponent(shapes: taps))
        entity.components.set(InputTargetComponent())
        root.addChild(entity)
        pieces.append(Piece(key: key, entity: entity, role: role, offset: offset, centre: centre))
    }

    // MARK: Building blocks

    private func model(_ mesh: MeshResource, _ material: RealityKit.Material, at position: SIMD3<Float>) -> ModelEntity {
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.position = position
        return entity
    }

    private static func block(_ size: SIMD3<Float>, at centre: SIMD3<Float>) -> ShapeResource {
        ShapeResource.generateBox(size: size).offsetBy(translation: centre)
    }

    /// A short cylinder lying along X.
    private static func drum(radius: Float, from x0: Float, to x1: Float) -> ShapeResource {
        ShapeResource.generateConvex(from: .generateCylinder(height: x1 - x0, radius: radius))
            .offsetBy(rotation: simd_quatf(angle: .pi / 2, axis: [0, 0, 1]), translation: [(x0 + x1) / 2, 0, 0])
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

/// Finishes for each part. The palette matches the part buttons; what changes is how each
/// surface takes light: machined iron, painted casting, polished steel, matte rubber.
@MainActor
private struct BrakeMaterials {
    let disc: PhysicallyBasedMaterial
    let hat, vanes, hub, steel, piston, caliper, bracket, friction, backing, rubber, hoseRubber, fluid: PhysicallyBasedMaterial

    init() {
        let finish = SculptedFinish()

        hat = finish(Color(red: 0.66, green: 0.68, blue: 0.71), roughness: 0.46, metallic: 0.85)
        vanes = finish(Color(red: 0.42, green: 0.43, blue: 0.46), roughness: 0.7, metallic: 0.5)
        hub = finish(Color(red: 0.55, green: 0.58, blue: 0.63), roughness: 0.42, metallic: 0.8)
        steel = finish(Color(red: 0.86, green: 0.87, blue: 0.89), roughness: 0.22, metallic: 1)
        piston = finish(.agAccent, roughness: 0.26, metallic: 0.85)
        caliper = finish(Color.agPrimary.mix(with: .black, by: 0.14), roughness: 0.5, coat: 0.45)
        bracket = finish(.agMutedForeground, roughness: 0.48, metallic: 0.55)
        rubber = finish(Color(red: 0.075, green: 0.075, blue: 0.085), roughness: 0.62)

        // The hose is generated on the fly and the pads come from CAD, so neither has baked shading.
        hoseRubber = finish(Color(red: 0.06, green: 0.06, blue: 0.07), roughness: 0.55, baked: false)
        var block = finish(.agTerracotta, roughness: 0.88, baked: false)
        block.faceCulling = .none
        friction = block
        var plate = finish(Color(red: 0.20, green: 0.21, blue: 0.24), roughness: 0.45, metallic: 0.5, baked: false)
        plate.faceCulling = .none
        backing = plate

        var glow = finish(.agAccent, roughness: 0.4, baked: false)
        glow.emissiveColor = .init(color: UIColor(.agAccent))
        glow.emissiveIntensity = 0.8
        fluid = glow

        // Friction rings: bright where the pads polish them, duller at both edges, with fine
        // lathe rings and highlights stretched along them.
        var machined = finish(.white, roughness: 1, metallic: 1)
        if let color = SculptedFinish.texture(across: SculptedFinish.shades, down: 512, semantic: .color, SculptedFinish.contact, { r in
            0.56 + (0.20 + 0.035 * Self.lathe(r)) * Self.sweptBand(r)
        }) { machined.baseColor = .init(tint: .white, texture: .init(color)) }
        if let rough = SculptedFinish.texture(down: 512, semantic: .raw, { _ in [1, 1, 1] }, { r in
            0.55 - 0.23 * Self.sweptBand(r) + 0.05 * Self.lathe(r)
        }) { machined.roughness = .init(scale: 1, texture: .init(rough)) }
        machined.anisotropyLevel = .init(floatLiteral: 0.6)
        disc = machined
    }

    // MARK: Disc finish

    /// 1 where the pads touch the disc, 0 at the unswept lips. `r` runs from the inner to the outer edge.
    private static func sweptBand(_ r: Float) -> Float {
        func step(_ a: Float, _ b: Float) -> Float { let t = min(1, max(0, (r - a) / (b - a))); return t * t * (3 - 2 * t) }
        return step(0.27, 0.31) * (1 - step(0.83, 0.86))
    }

    /// Fine, uneven rings left by the lathe, from -1 to 1.
    private static func lathe(_ r: Float) -> Float {
        (sin(r * 311) + sin(r * 197 + 1.3) + sin(r * 523 + 0.4)) / 3
    }
}

// MARK: - Custom meshes

private enum BrakeMesh {
    /// Loads BrakePads.bin: inboard friction, inboard backing, outboard friction, outboard
    /// backing. Each is vertex count, index count (UInt32), positions, normals, indices,
    /// already placed in scene units.
    static func pads() -> [(friction: MeshResource, backing: MeshResource)]? {
        guard let url = Bundle.main.url(forResource: "BrakePads", withExtension: "bin"),
              let data = try? Data(contentsOf: url) else { return nil }
        var offset = 0
        func read<T>(_ count: Int, _: T.Type) -> [T]? {
            let size = count * MemoryLayout<T>.size
            guard offset + size <= data.count else { return nil }
            let values = data[offset..<offset + size].withUnsafeBytes { Array($0.bindMemory(to: T.self)) }
            offset += size
            return values
        }
        func mesh() -> MeshResource? {
            guard let header = read(2, UInt32.self),
                  let p = read(Int(header[0]) * 3, Float.self),
                  let n = read(Int(header[0]) * 3, Float.self),
                  let i = read(Int(header[1]), UInt32.self) else { return nil }
            var d = MeshDescriptor()
            d.positions = MeshBuffer(stride(from: 0, to: p.count, by: 3).map { SIMD3(p[$0], p[$0 + 1], p[$0 + 2]) })
            d.normals = MeshBuffer(stride(from: 0, to: n.count, by: 3).map { SIMD3(n[$0], n[$0 + 1], n[$0 + 2]) })
            d.primitives = .triangles(i)
            return try? MeshResource.generate(from: [d])
        }
        guard let a = mesh(), let b = mesh(), let c = mesh(), let e = mesh() else { return nil }
        return [(a, b), (c, e)]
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
