import SwiftUI
import RealityKit
import UIKit

extension SuspensionPart {
    /// Camera angle that shows the part best.
    var view: StrutCameraView {
        switch self {
        case .spring: StrutCameraView(yaw: 1.35, pitch: 0.22, zoom: 1.85)
        case .shock: StrutCameraView(yaw: 1.45, pitch: 0.15, zoom: 1.6)
        case .arm: StrutCameraView(yaw: 1.0, pitch: 0.85, zoom: 1.7)
        case .knuckle: StrutCameraView(yaw: 1.15, pitch: 0.3, zoom: 1.9)
        }
    }
}

/// A camera angle: turn around the vertical axis, tilt down from above, and zoom.
struct StrutCameraView: Equatable {
    var yaw: Float
    var pitch: Float
    var zoom: Float

    /// Three-quarter view from inside the car, slightly above, so the wheel sits behind the strut.
    static let home = StrutCameraView(yaw: 1.12, pitch: 0.34, zoom: 1.05)
}

/// Simplified quarter-car: the car's share of weight on one wheel (sprung mass) sitting on a
/// spring and shock absorber, above the wheel and tyre (unsprung mass) which sit on the road.
/// Displacements are metres from the resting position.
struct QuarterCar {
    static let bodyMass: Float = 320
    static let wheelMass: Float = 40
    static let springRate: Float = 18_000      // about 1.2 bounces per second
    static let tyreRate: Float = 180_000
    /// Suspension travel either way before the rubber bump stops take over.
    static let travel: Float = 0.065

    /// Healthy shocks are close to how a road car is tuned; worn ones have lost most of their damping.
    static func damping(worn: Bool) -> Float {
        let ratio: Float = worn ? 0.10 : 0.45
        return 2 * ratio * (springRate * bodyMass).squareRoot()
    }

    var damping: Float
    var body: Float = 0, bodySpeed: Float = 0
    var wheel: Float = 0, wheelSpeed: Float = 0

    /// Wheel height above the body's resting position, positive when the spring is squashed.
    var compression: Float { wheel - body }

    var isSettled: Bool {
        abs(body) < 0.0015 && abs(bodySpeed) < 0.01 && abs(wheel) < 0.0015 && abs(wheelSpeed) < 0.02
    }

    mutating func step(road: Float, dt: Float) {
        let c = compression
        var spring = Self.springRate * c
        if c > Self.travel { spring += 300_000 * (c - Self.travel) }
        if c < -Self.travel { spring += 300_000 * (c + Self.travel) }
        let damper = damping * (wheelSpeed - bodySpeed)
        // The tyre can only push, never pull, so the wheel may briefly leave the road.
        let tyre = max(-(Self.bodyMass + Self.wheelMass) * 9.81, Self.tyreRate * (road - wheel))

        bodySpeed += (spring + damper) / Self.bodyMass * dt
        wheelSpeed += (tyre - spring - damper) / Self.wheelMass * dt
        body += bodySpeed * dt
        wheel += wheelSpeed * dt
    }
}

/// A MacPherson strut front corner, driven by `QuarterCar`. The sculpted parts come from
/// SuspensionParts.bin (see `BrakePartsFile`), the brake behind the wheel from BrakeParts.bin.
/// The spring is generated here so it can squash.
/// Metres, Y up, +X towards the outside of the car (the wheel), +Z forwards.
@MainActor
final class SuspensionStrutScene {
    struct Target {
        var camera = StrutCameraView.home
        var selection: SuspensionPart?
        var worn = false
        var runID = 0
        var reduceMotion = false
        var active = true
    }

    var target = Target()
    /// Called once the car has settled after a bump, with whether the shocks were worn.
    var onSettled: ((Bool) -> Void)?

    // MARK: Layout at rest

    private static let tyreRadius: Float = 0.33
    private static let wheelCentre = SIMD3<Float>(0.10, tyreRadius, 0)
    private static let ballJoint = SIMD3<Float>(-0.03, 0.17, 0)
    private static let armPivot = SIMD3<Float>(-0.36, 0.22, 0)
    private static let armSpread: Float = 0.15
    private static let strutBottom = SIMD3<Float>(-0.09, 0.42, 0)
    private static let strutTop = SIMD3<Float>(-0.185, 0.96, 0)
    private static let lowerSeat: Float = 0.26       // up the housing from the strut bottom
    private static let upperSeat: Float = 0.06       // down from the top mount
    private static let housingLength: Float = 0.32
    private static let rodLength: Float = 0.34
    private static let homeFocus = SIMD3<Float>(-0.08, 0.455, 0)
    private static let springWire: Float = 0.0115
    private static let roadX: ClosedRange<Float> = -0.20...0.40

    private static let bumpHeight: Float = 0.07
    private static let bumpHalfLength: Float = 0.22
    private static let speed: Float = 2.5
    private static let bumpStart: Float = 1.0
    private static let roadHalfLength: Float = 0.56
    private static let dashSpacing: Float = 0.56

    private static var armLength: Float { simd_length((ballJoint - armPivot).xy) }

    // MARK: Entities

    private let root = Entity()
    /// Camera and lights.
    private var fixtures: [Entity] = []
    private var subscription: EventSubscription?
    private var building: Task<Void, Never>?

    private let chassis = Entity()
    private let arm = Entity()
    private let knuckle = Entity()
    private let wheel = Entity()
    private let wheelSpin = Entity()
    private let housing = Entity()
    private let rod = Entity()
    private var spring = ModelEntity()
    private var springMesh: CoilSpringMesh?
    private let bump = Entity()
    private let shadow = Entity()
    private let road = Entity()
    private var dashes: [Entity] = []

    private var groups: [(part: SuspensionPart?, entities: [Entity], dim: Float, castsShadow: Bool)] = []
    private var shownOpacity: [Float] = []

    // MARK: Animated state

    private var car = QuarterCar(damping: QuarterCar.damping(worn: false))
    private var runID = 0
    private var running = false
    private var runWorn = false
    private var runTime: Float = 0
    private var spin: Float = 0
    private var yaw = StrutCameraView.home.yaw
    private var pitch = StrutCameraView.home.pitch
    private var zoom: Float = 1
    private var focus = SuspensionStrutScene.homeFocus
    private var opacity: [Float] = []
    private var tyreDrop: [(offset: Float, drop: Float)] = []

    // MARK: Setup

    /// Adds the scene to a RealityView. The parts are built once and simply re-attached when
    /// the view comes back on screen.
    func attach(to content: RealityViewCameraContent) async {
        // A task of its own, so scrolling away mid-load can't leave the scene half built.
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

    private func build() async {
        let camera = PerspectiveCamera()
        camera.camera.fieldOfViewInDegrees = 30
        camera.look(at: .zero, from: [0, 0, 2.45], relativeTo: nil)
        await buildParts()
        fixtures = [camera] + (await StudioLighting.make(for: root, radius: 0.68))

        let r = Self.tyreRadius
        tyreDrop = (0...40).map { i in
            let s = -0.2 + 0.4 * Float(i) / 40
            return (s, r - (r * r - s * s).squareRoot())
        }
        opacity = Array(repeating: 1, count: groups.count)
        shownOpacity = opacity
        pose()
    }

    func detach() {
        subscription?.cancel()
        subscription = nil
    }

    func part(for entity: Entity) -> SuspensionPart? {
        var node: Entity? = entity
        while let current = node {
            if let part = SuspensionPart(rawValue: current.name) { return part }
            node = current.parent
        }
        return nil
    }

    // MARK: Frame update

    private func tick(_ rawDelta: Float) {
        guard target.active else { return }
        let dt = min(max(rawDelta, 0), 0.05)
        let snap = target.reduceMotion
        func ease(_ value: Float, _ goal: Float, _ rate: Float) -> Float {
            snap ? goal : value + (goal - value) * (1 - exp(-rate * dt))
        }

        if target.runID != runID {
            runID = target.runID
            runWorn = target.worn
            car = QuarterCar(damping: QuarterCar.damping(worn: runWorn))
            running = true
            runTime = 0
        }

        // Step the physics in small slices so the stiff tyre stays stable.
        var remaining = dt
        while remaining > 1e-6 {
            let h = min(0.0005, remaining)
            car.step(road: running ? roadHeight(at: runTime) : 0, dt: h)
            if running { runTime += h }
            remaining -= h
        }
        if running {
            spin += Self.speed * dt / Self.tyreRadius
            let bumpGone = Self.bumpStart - Self.speed * runTime < -Self.roadHalfLength
            if (bumpGone && car.isSettled) || runTime > 9 {
                running = false
                onSettled?(runWorn)
            }
        }
        pose()

        // Highlight: the chosen part stays solid, everything else fades back.
        for (index, group) in groups.enumerated() {
            let goal: Float = target.selection == nil || target.selection == group.part ? 1 : group.dim
            opacity[index] = ease(opacity[index], goal, 8)
            if abs(opacity[index] - shownOpacity[index]) > 0.002 {
                shownOpacity[index] = opacity[index]
                // A faded part shouldn't throw a solid shadow on the one being shown.
                let casts = opacity[index] > 0.6
                if casts != group.castsShadow {
                    groups[index].castsShadow = casts
                    group.entities.forEach { Self.setCastsShadow(casts, on: $0) }
                }
                for entity in group.entities {
                    if opacity[index] > 0.995 {
                        entity.components.remove(OpacityComponent.self)
                    } else {
                        entity.components.set(OpacityComponent(opacity: opacity[index]))
                    }
                }
            }
        }

        // Camera: orbit the selected part, or the whole corner.
        yaw = ease(yaw, target.camera.yaw, 7)
        pitch = ease(pitch, target.camera.pitch, 7)
        zoom = ease(zoom, target.camera.zoom, 7)
        let goalFocus = target.selection.map(focusPoint) ?? Self.homeFocus
        focus = snap ? goalFocus : focus + (goalFocus - focus) * (1 - exp(-5 * dt))

        let turn = simd_quatf(angle: pitch, axis: [1, 0, 0]) * simd_quatf(angle: yaw, axis: [0, 1, 0])
        root.orientation = turn
        root.scale = [zoom, zoom, zoom]
        root.position = -turn.act(focus) * zoom
    }

    /// How high the bump lifts a rigid tyre rolling over it.
    private func roadHeight(at t: Float) -> Float {
        let centre = Self.bumpStart - Self.speed * t
        let a = Self.bumpHalfLength
        guard abs(centre) < a + 0.21 else { return 0 }
        var lift: Float = 0
        for sample in tyreDrop {
            let d = sample.offset - centre
            guard abs(d) < a else { continue }
            let c = cos(.pi * d / (2 * a))
            lift = max(lift, Self.bumpHeight * c * c - sample.drop)
        }
        return lift
    }

    // MARK: Kinematics

    private struct Pose {
        var body: Float
        var knuckleShift: SIMD3<Float>
        var armAngle: Float
        var pivot: SIMD3<Float>
        var strutBottom: SIMD3<Float>
        var strutTop: SIMD3<Float>
        var axis: SIMD3<Float>
        var length: Float
    }

    private var current: Pose?

    private func solve() -> Pose {
        // Keep within the strut's travel so nothing can pull apart, whatever the physics does.
        let limit: Float = 0.078
        let body = car.body
        let wheel = body + min(max(car.compression, -limit), limit)

        let pivot = Self.armPivot + [0, body, 0]
        let jointHeight = Self.ballJoint.y + wheel
        let sine = min(max((jointHeight - pivot.y) / Self.armLength, -0.95), 0.95)
        let angle = asin(sine)
        let jointX = pivot.x + Self.armLength * cos(angle)
        let shift = SIMD3<Float>(jointX - Self.ballJoint.x, wheel, 0)

        let bottom = Self.strutBottom + shift
        let top = Self.strutTop + [0, body, 0]
        let axis = simd_normalize(top - bottom)
        return Pose(body: body, knuckleShift: shift, armAngle: angle, pivot: pivot,
                    strutBottom: bottom, strutTop: top, axis: axis, length: simd_length(top - bottom))
    }

    private func pose() {
        let p = solve()
        current = p
        let up = SIMD3<Float>(0, 1, 0)
        let along = simd_quatf(from: up, to: p.axis)

        chassis.position = [0, p.body, 0]
        arm.position = p.pivot
        arm.orientation = simd_quatf(angle: p.armAngle, axis: [0, 0, 1])
        knuckle.position = p.knuckleShift
        wheel.position = Self.wheelCentre + p.knuckleShift
        wheelSpin.orientation = simd_quatf(angle: spin, axis: [1, 0, 0])
        housing.position = p.strutBottom
        housing.orientation = along
        rod.position = p.strutTop
        rod.orientation = along

        spring.position = p.strutBottom + p.axis * (Self.lowerSeat + Self.springWire)
        spring.orientation = along
        springMesh?.update(length: p.length - Self.lowerSeat - Self.upperSeat - 2 * Self.springWire)

        shadow.position = [Self.wheelCentre.x + p.knuckleShift.x, 0.001, 0]

        // Lane markings roll past at the car's speed.
        let rolled = (Self.speed * runTime).truncatingRemainder(dividingBy: Self.dashSpacing)
        for (i, dash) in dashes.enumerated() {
            let z = Float(i - 1) * Self.dashSpacing + Self.dashSpacing / 2 - rolled
            let half = min(0.13, Self.roadHalfLength - 0.02 - abs(z))
            dash.isEnabled = half > 0.005
            dash.position = [Self.roadX.upperBound - 0.075, 0.0006, z]
            dash.scale = [1, 1, max(half, 0.005) / 0.13]
        }

        let centre = Self.bumpStart - Self.speed * runTime
        bump.isEnabled = running && abs(centre) < Self.roadHalfLength + 0.2
        bump.position = [0, 0, centre]
        let edge = Self.roadHalfLength - Self.bumpHalfLength
        let fade = min(1, max(0, (Self.roadHalfLength - abs(centre)) / (Self.roadHalfLength - edge)))
        // It fades back with the road when a part is lit up.
        bump.components.set(OpacityComponent(opacity: fade * (opacity.last ?? 1)))
    }

    private func focusPoint(_ part: SuspensionPart) -> SIMD3<Float> {
        let p = current ?? solve()
        switch part {
        case .spring:
            return p.strutBottom + p.axis * (Self.lowerSeat + (p.length - Self.lowerSeat - Self.upperSeat) / 2)
        case .shock:
            return p.strutBottom + p.axis * (p.length * 0.45)
        case .arm:
            let joint = Self.ballJoint + p.knuckleShift
            return (p.pivot + joint) / 2
        case .knuckle:
            return [-0.03 + p.knuckleShift.x, Self.wheelCentre.y + p.knuckleShift.y, 0]
        }
    }

    // MARK: Parts

    private func buildParts() async {
        let m = StrutMaterials()
        guard let file = await BrakePartsFile.load("SuspensionParts") else { return }

        /// Adds sculpted meshes to a part, each with its own finish.
        func sculpt(_ entity: Entity, _ parts: [(name: String, material: RealityKit.Material)],
                    from file: BrakePartsFile) async {
            for part in parts {
                if let mesh = await file.mesh(part.name) {
                    entity.addChild(ModelEntity(mesh: mesh, materials: [part.material]))
                }
            }
        }

        buildRoad(m)

        // Car body, cut open: the wheel arch, the tower the strut bolts up into, and the frame
        // the control arm hinges on.
        await sculpt(chassis, [("chassis", m.body), ("chassissteel", m.steel)], from: file)

        // Control arm, drawn from its hinge line out to the ball joint.
        await sculpt(arm, [("arm", m.arm), ("bushes", m.rubber), ("armsteel", m.steel), ("armboot", m.rubber)], from: file)
        let reach = simd_length(SIMD2(Self.armLength, Self.armSpread)), lean = atan2(Self.armSpread, Self.armLength)
        makeTappable(arm, as: .arm, [Float(-1), 1].map { side in
            ShapeResource.generateBox(size: [reach + 0.05, 0.05, 0.07])
                .offsetBy(rotation: simd_quatf(angle: side * lean, axis: [0, 1, 0]),
                          translation: [Self.armLength / 2, 0, side * Self.armSpread / 2])
        })

        // Steering knuckle, and the wheel and brake it carries.
        await sculpt(knuckle, [("knuckle", m.knuckle), ("knucklesteel", m.steel)], from: file)
        makeTappable(knuckle, as: .knuckle, [
            Self.block([0.07, 0.30, 0.06], at: [-0.012, 0.34, 0]),
            Self.block([0.05, 0.10, 0.15], at: [0.005, Self.wheelCentre.y, -0.02]),
        ])
        wheel.position = Self.wheelCentre
        await sculpt(wheelSpin, [("tyre", m.tyre), ("rim", m.rim), ("nuts", m.steel)], from: file)
        if let brakes = await BrakePartsFile.load() {
            let disc = Entity(), caliper = Entity()
            disc.position = [-0.0145, 0, 0]
            await sculpt(disc, [("rings", m.disc), ("vanes", m.brakeCast), ("hat", m.brakeCast), ("hub", m.knuckle)], from: brakes)
            wheelSpin.addChild(disc)
            // The caliper sits ahead of the axle, on the knuckle's two lugs.
            caliper.position = disc.position
            caliper.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
            await sculpt(caliper, [("caliper", m.brakeCast), ("bracket", m.brakeDark), ("pins", m.steel), ("boots", m.rubber)], from: brakes)
            for side: Float in [-1, 1] {
                caliper.addChild(model(.generateBox(size: [0.013, 0.041, 0.090], cornerRadius: 0.003), m.rubber,
                                       at: [side * 0.020, 0.109, 0]))
            }
            wheel.addChild(caliper)
        }
        wheel.addChild(wheelSpin)
        // Nothing to pick on the wheel, but it stops taps reaching parts hidden behind it.
        wheel.components.set(CollisionComponent(shapes: [Self.block([0.14, 0.62, 0.62], at: [0.035, 0, 0])]))
        wheel.components.set(InputTargetComponent())

        // Shock absorber: the tube bolted to the knuckle, and the rod hanging from the body.
        await sculpt(housing, [("housing", m.shock), ("bracket", m.shockDark), ("seal", m.rubber)], from: file)
        makeTappable(housing, as: .shock, [
            Self.block([0.075, 0.32, 0.075], at: [0, 0.16, 0]), Self.block([0.09, 0.09, 0.05], at: [0.02, 0.045, 0]),
        ])
        await sculpt(rod, [("upperseat", m.shockDark), ("bumpstop", m.rubber), ("topmount", m.rubber)], from: file)
        if let chrome = try? StrutMesh.lathe(StrutMesh.roundedCylinderProfile(radius: 0.011, from: -Self.rodLength, to: -0.01, bevel: 0.004)) {
            rod.addChild(model(chrome, m.chrome, at: .zero))
        }
        makeTappable(rod, as: .shock, [Self.block([0.15, 0.055, 0.15], at: [0, -0.028, 0])])

        // Spring between the two seats.
        let length = simd_length(Self.strutTop - Self.strutBottom) - Self.lowerSeat - Self.upperSeat - 2 * Self.springWire
        if let coil = try? CoilSpringMesh(turns: 5.5, coilRadius: 0.076, wireRadius: Self.springWire, length: length) {
            springMesh = coil
            spring = ModelEntity(mesh: coil.resource, materials: [m.spring])
            // A fixed tap target around the coils; the shock inside is reached by its exposed tube.
            makeTappable(spring, as: .spring, [Self.block([0.2, 0.2, 0.2], at: [0, 0.10, 0])])
        }

        for part in [chassis, arm, knuckle, wheel, housing, rod, spring] { root.addChild(part) }
        groups = [
            (.spring, [spring], 0.12, true),
            (.shock, [housing, rod], 0.12, true),
            (.arm, [arm], 0.12, true),
            (.knuckle, [knuckle], 0.12, true),
            (nil, [chassis, wheel], 0.10, true),
            (nil, [road, shadow], 0.30, true),          // stays last: the bump follows it
        ]
    }

    private func buildRoad(_ m: StrutMaterials) {
        let width = Self.roadX.upperBound - Self.roadX.lowerBound, middle = (Self.roadX.upperBound + Self.roadX.lowerBound) / 2
        road.addChild(model(.generateBox(size: [width, 0.03, Self.roadHalfLength * 2], cornerRadius: 0.012), m.road,
                            at: [middle, -0.015, 0]))
        for _ in 0..<3 {
            let dash = model(.generateBox(size: [0.032, 0.0012, 0.26], cornerRadius: 0.0005), m.paint, at: .zero)
            dashes.append(dash)
            road.addChild(dash)
        }
        // Soft contact shadow where the tyre meets the road.
        for (i, scale) in [Float(1), 0.8, 0.6, 0.42].enumerated() {
            let disc = model(.generateCylinder(height: 0.0004, radius: 0.15), m.shadow, at: [0, Float(i) * 0.0002, 0])
            disc.scale = [scale * 0.85, 1, scale * 1.3]
            shadow.addChild(disc)
        }
        root.addChild(road)
        root.addChild(shadow)

        // Speed bump, striped so it reads as one straight away.
        let stripes = 6
        let from = Self.roadX.lowerBound + 0.02, step = (width - 0.04) / Float(stripes)
        for i in 0..<stripes {
            let x = from + Float(i) * step
            if let hump = try? StrutMesh.hump(halfLength: Self.bumpHalfLength, height: Self.bumpHeight, from: x, to: x + step) {
                bump.addChild(model(hump, i.isMultiple(of: 2) ? m.bump : m.stripe, at: .zero))
            }
        }
        root.addChild(bump)
    }

    /// Names a part and gives it simple shapes that make it selectable.
    private func makeTappable(_ entity: Entity, as part: SuspensionPart, _ shapes: [ShapeResource]) {
        entity.name = part.rawValue
        entity.components.set(CollisionComponent(shapes: shapes))
        entity.components.set(InputTargetComponent())
    }

    private static func block(_ size: SIMD3<Float>, at centre: SIMD3<Float>) -> ShapeResource {
        ShapeResource.generateBox(size: size).offsetBy(translation: centre)
    }

    private static func setCastsShadow(_ casts: Bool, on entity: Entity) {
        if entity is ModelEntity { entity.components.set(DynamicLightShadowComponent(castsShadow: casts)) }
        entity.children.forEach { setCastsShadow(casts, on: $0) }
    }

    // MARK: Building blocks

    private func model(_ mesh: MeshResource, _ material: RealityKit.Material, at position: SIMD3<Float>,
                       rotation: simd_quatf = simd_quatf(angle: 0, axis: [1, 0, 0])) -> ModelEntity {
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.position = position
        entity.orientation = rotation
        return entity
    }
}

private extension SIMD3 where Scalar == Float {
    var xy: SIMD2<Float> { [x, y] }
}

// MARK: - Materials

/// Finishes in the app's own colours, matching the 2D pictures of the same parts.
@MainActor
private struct StrutMaterials {
    let spring, shock, shockDark, arm, body, knuckle, steel, chrome, rubber: PhysicallyBasedMaterial
    let tyre, rim, disc, brakeCast, brakeDark, road, paint, bump, stripe: PhysicallyBasedMaterial
    let shadow: UnlitMaterial

    init() {
        let finish = SculptedFinish()
        spring = finish(.agPrimary, roughness: 0.42, coat: 0.6, baked: false)
        shock = finish(.agTerracotta, roughness: 0.46, coat: 0.5)
        shockDark = finish(Color.agTerracotta.mix(with: .black, by: 0.28), roughness: 0.5, coat: 0.2)
        arm = finish(.agAccent, roughness: 0.45, coat: 0.4)
        body = finish(Color.theme.card.mix(with: .agMutedForeground, by: 0.72), roughness: 0.48, coat: 0.5)
        knuckle = finish(Color(red: 0.50, green: 0.53, blue: 0.58), roughness: 0.5, metallic: 0.65)
        steel = finish(Color(red: 0.80, green: 0.81, blue: 0.84), roughness: 0.28, metallic: 1)
        chrome = finish(Color(red: 0.92, green: 0.93, blue: 0.95), roughness: 0.12, metallic: 1, baked: false)
        rubber = finish(Color(red: 0.075, green: 0.075, blue: 0.085), roughness: 0.62)
        tyre = finish(Color(red: 0.085, green: 0.087, blue: 0.095), roughness: 0.78)
        rim = finish(Color(red: 0.80, green: 0.81, blue: 0.84), roughness: 0.32, metallic: 0.9, coat: 0.4)
        disc = finish(Color(red: 0.70, green: 0.71, blue: 0.73), roughness: 0.34, metallic: 1)
        brakeCast = finish(Color(red: 0.42, green: 0.44, blue: 0.48), roughness: 0.55, metallic: 0.6)
        brakeDark = finish(Color(red: 0.28, green: 0.29, blue: 0.33), roughness: 0.55, metallic: 0.5)
        paint = finish(Color.theme.card, roughness: 0.8, baked: false)
        bump = finish(Color.theme.ink.mix(with: .agMutedForeground, by: 0.35), roughness: 0.85, baked: false)
        stripe = finish(.agAccent, roughness: 0.7, baked: false)

        // Asphalt: a grey speckle, the same every time.
        var asphalt = finish(Color.theme.mutedText.mix(with: .theme.card, by: 0.42), roughness: 0.95, baked: false)
        var seed: UInt32 = 7
        if let grain = SculptedFinish.texture(width: 256, height: 256, semantic: .color, pixel: { _, _ in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let speck = Float(seed >> 16 & 255) / 255
            return SIMD3(repeating: 0.88 + 0.12 * speck * speck)
        }) { asphalt.baseColor.texture = .init(grain) }
        road = asphalt

        var soft = UnlitMaterial(color: .black)
        soft.blending = .transparent(opacity: .init(floatLiteral: 0.08))
        shadow = soft
    }
}
