import Combine
import Foundation
import RealityKit
import SwiftUI
import UIKit
import simd

/// One thing the learner can pick in the engine bay, with its text from battery_parts.json.
struct BatteryPart: Decodable, Identifiable, Hashable {
    enum Group: String, Decodable { case power, background, inside }

    let id: String
    /// Names of the entities in EngineBay.usdz that make up this part.
    let entities: [String]
    let group: Group
    let title: String
    let short: String
    let detail: String

    static let all: [BatteryPart] = {
        guard let url = Bundle.main.url(forResource: "battery_parts", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let parts = try? JSONDecoder().decode([BatteryPart].self, from: data) else {
            assertionFailure("battery_parts.json is missing or unreadable")
            return []
        }
        return parts
    }()

    var isAcid: Bool { id == "acid" }

    /// What a part does for the battery. Sets its color as glass, and the dot by its name.
    enum Role { case battery, charging, sharing, wear, other }

    var role: Role {
        switch id {
        case "alternator", "alternator_pulley", "drive_belt", "crank_pulley", "water_pump_pulley",
             "charge_cable", "engine_block", "negative_plates", "acid": .charging
        case "fuse_box", "fuses", "headlight_left", "separators": .sharing
        case "sulfate_crust", "sediment": .wear
        case "cell_walls", "cell_links": .other
        default: group == .background ? .other : .battery
        }
    }
}

extension BatteryPart.Role {
    var color: Color {
        switch self {
        case .battery: Color(red: 0.93, green: 0.50, blue: 0.33)
        case .charging: Color(red: 0.30, green: 0.58, blue: 0.90)
        case .sharing: Color(red: 0.36, green: 0.70, blue: 0.44)
        case .wear: Color(red: 0.93, green: 0.74, blue: 0.27)
        case .other: Color(red: 0.66, green: 0.68, blue: 0.72)
        }
    }
}

/// A camera angle: turn around the vertical axis, tilt down from above, and zoom.
struct BatteryCameraView: Equatable {
    var yaw: Float
    var pitch: Float
    var zoom: Float

    /// The whole engine bay from the front, slightly above and towards the battery's side.
    static let home = BatteryCameraView(yaw: -0.32, pitch: 0.48, zoom: 1.12)
}

/// Where the label's dot sits in the view. Kept apart from the scene so that only the label
/// redraws while the model moves.
@Observable
final class BatteryCallout {
    var point: CGPoint?
}

/// The engine bay from EngineBay.usdz, drawn like a technical model: outlined parts over a
/// floor grid, with everything but the chosen part turned to glass. Metres, Y up, the car's front faces +Z.
/// The model turns in place under still lights while the camera slides and moves closer.
@MainActor
final class Battery3DScene {
    struct Target {
        var camera = BatteryCameraView.home
        var selection: BatteryPart?
        var inside = false
        var reduceMotion = false
        var active = true
        var size = CGSize.zero
    }

    var target = Target()
    let callout = BatteryCallout()

    /// Everything that hides the plates, or gets in the way of them, in the inside view.
    private static let casing: Set<String> = [
        "battery", "battery_tray", "acid", "car_body", "radiator", "headlight_left", "headlight_right",
    ]
    /// How far the camera sits from the model at a zoom of 1.
    private static let distance: Float = 3.7
    private static let fieldOfView: Float = 30
    private static let seeThroughAcid: Float = 0.45

    /// The view's shape that the camera angles are set for. Narrower views step back to fit.
    private static let widthToHeight: Float = 1.13

    private enum Look { case solid, chosen, glass, seeThrough, hidden }

    /// One named entity of the model.
    private struct Piece {
        let entity: Entity
        let part: BatteryPart
        /// A copy in clear, colored glass that takes over when the part isn't the chosen one.
        let glass: Entity
        let outline: ModelEntity?
        var opacity: Float
        var shownOpacity: Float = 1
        var look = Look.solid
        /// The look its outline was last drawn for.
        var lineLook = Look.solid
        var isGlass = false
        var castsShadow = true
    }

    private let root = Entity()
    private let camera = PerspectiveCamera()
    private var lights: [Entity] = []
    private var pieces: [Piece] = []
    /// Middle and radius of each part, by part id, measured from the middle of the model.
    /// Shared, since every copy of the model measures the same.
    private static var bounds: [String: (centre: SIMD3<Float>, radius: Float)] = [:]
    /// The point on each part, by part id, that its label points to.
    private var anchors: [String: SIMD3<Float>] = [:]
    private var chosenLine: [BatteryPart.Role: UnlitMaterial] = [:]
    private let solidLine = BatteryLineArt.line(.black, opacity: 0.55)
    private let glassLine = BatteryLineArt.line(.white, opacity: 0.3)
    private var subscription: (any Cancellable)?

    // MARK: Animated state

    private var yaw = BatteryCameraView.home.yaw
    private var pitch = BatteryCameraView.home.pitch
    private var zoom = BatteryCameraView.home.zoom
    private var focus = SIMD3<Float>.zero
    /// The case has started to fade, which waits until the camera is close to the battery.
    private var opened = false
    /// Has drawn a frame. The first one goes straight to the target, so a new copy of the
    /// model opens where the last one was left.
    private var started = false

    // MARK: Setup

    /// Loads the model and adds it to a view. Call it once.
    func attach(to view: ARView) async {
        await build()
        let world = AnchorEntity(world: .zero)
        world.addChild(camera)
        lights.forEach { world.addChild($0) }
        world.addChild(root)
        view.scene.addAnchor(world)
        subscription = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            let dt = Float(event.deltaTime)
            MainActor.assumeIsolated { self?.tick(dt) }
        }
    }

    private func build() async {
        camera.camera.fieldOfViewInDegrees = Self.fieldOfView
        camera.camera.fieldOfViewOrientation = .vertical

        guard let model = try? await Entity(named: "EngineBay", in: .main) else {
            assertionFailure("EngineBay.usdz is missing or unreadable")
            return
        }
        // The model stands on its origin, so drop it by half its height.
        model.position.y -= model.visualBounds(relativeTo: nil).center.y
        root.addChild(model)

        var missing: [String] = []
        for part in BatteryPart.all {
            var box = BoundingBox()
            var points: [SIMD3<Float>] = []
            for name in part.entities {
                guard let entity = model.findEntity(named: name) else { missing.append(name); continue }
                box.formUnion(entity.visualBounds(relativeTo: root))
                await makeTappable(entity)
                let shapes = BatteryLineArt.surfaces(of: entity, relativeTo: root)
                points += shapes.flatMap(\.positions)
                let lines = await Task.detached { BatteryLineArt.edges(of: shapes) }.value
                let outline = BatteryLineArt.entity(lines: lines, material: solidLine)
                if let outline { root.addChild(outline) }
                pieces.append(Piece(entity: entity, part: part, glass: Self.glassCopy(of: entity, color: part.role.color), outline: outline,
                                    opacity: part.group == .inside ? 0 : 1))
            }
            if !box.isEmpty {
                Self.bounds[part.id] = (box.center, simd_length(box.extents) / 2)
                // The point of the part nearest the top middle, so the label never points at air.
                let top = SIMD3(box.center.x, box.max.y, box.center.z)
                anchors[part.id] = points.min { simd_distance_squared($0, top) < simd_distance_squared($1, top) }
            }
        }
        assert(missing.isEmpty, "Not in EngineBay.usdz: \(missing)")

        for role in Set(BatteryPart.all.map(\.role)) {
            chosenLine[role] = BatteryLineArt.line(UIColor(role.color.mix(with: .white, by: 0.35)), opacity: 0.9)
        }
        root.addChild(BatteryLineArt.grid(at: root.visualBounds(relativeTo: root).min.y))

        lights = await StudioLighting.make(for: root, radius: 0.95)
        soften(lights)
        applyLooks()
        pose()
    }

    /// Sits beside the original, and keeps its tap shapes so glass parts can still be picked.
    private static func glassCopy(of entity: Entity, color: Color) -> Entity {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: UIColor(color))
        material.roughness = 0.5
        func coat(_ entity: Entity) {
            if var model = entity.components[ModelComponent.self] {
                model.materials = Array(repeating: material, count: max(1, model.materials.count))
                entity.components.set(model)
                entity.components.set(DynamicLightShadowComponent(castsShadow: false))
            }
            entity.children.forEach(coat)
        }
        let copy = entity.clone(recursive: true)
        coat(copy)
        copy.isEnabled = false
        entity.parent?.addChild(copy)
        return copy
    }

    /// The studio is set up for darker, painted parts. Turned down here so the battery's pale
    /// metal doesn't wash out to white. The automatic kind of shadow also proved more
    /// dependable than the studio's fixed one when the view opens a second time.
    private func soften(_ lights: [Entity]) {
        for light in lights {
            if var sun = light.components[DirectionalLightComponent.self] {
                sun.intensity *= 0.5
                light.components.set(sun)
            }
            if light.components.has(DirectionalLightComponent.Shadow.self) {
                light.components.set(DirectionalLightComponent.Shadow(shadowProjection: .automatic(maximumDistance: 8), depthBias: 4))
            }
            if var glow = light.components[ImageBasedLightComponent.self] {
                glow.intensityExponent -= 0.45
                light.components.set(glow)
            }
        }
    }

    /// Gives every mesh of a part a tap shape that follows its surface.
    private func makeTappable(_ entity: Entity) async {
        if let mesh = entity.components[ModelComponent.self]?.mesh,
           let shape = try? await ShapeResource.generateStaticMesh(from: mesh) {
            entity.components.set(CollisionComponent(shapes: [shape]))
        }
        for child in entity.children { await makeTappable(child) }
    }

    // MARK: Picking

    /// The part under a point in the view. The selected part wins over anything faded in front
    /// of it, so tapping it again always lets go of it.
    func part(at point: CGPoint, in size: CGSize) -> BatteryPart? {
        guard size.height > 0, let scene = root.scene else { return nil }
        let reach = tan(Self.fieldOfView / 2 * .pi / 180)
        let half = Float(size.height / 2)
        let direction = SIMD3<Float>(
            (Float(point.x) - Float(size.width / 2)) / half * reach,
            (half - Float(point.y)) / half * reach,
            -1
        )
        let parts = scene.raycast(origin: camera.position, direction: simd_normalize(direction), length: 20, query: .all)
            .sorted { $0.distance < $1.distance }
            .compactMap { part(for: $0.entity) }
        return parts.first { $0 == target.selection } ?? parts.first
    }

    private func part(for entity: Entity) -> BatteryPart? {
        var node: Entity? = entity
        while let current = node {
            if let piece = pieces.first(where: { $0.entity === current || $0.glass === current }) {
                return isTappable(piece) ? piece.part : nil
            }
            node = current.parent
        }
        return nil
    }

    private func isTappable(_ piece: Piece) -> Bool {
        guard target.inside else { return piece.part.group != .inside }
        if piece.part.isAcid { return target.selection == piece.part }
        return !Self.casing.contains(piece.entity.name)
    }

    // MARK: Camera angles

    /// The model has been measured, so the angles below are right.
    static var isMeasured: Bool { !bounds.isEmpty }

    /// The angle that shows a part best, close enough to fill much of the view.
    func view(for part: BatteryPart) -> BatteryCameraView {
        guard let radius = Self.bounds[part.id]?.radius else { return .home }
        let zoom = min(5.8, max(1, Self.distance / (radius * 4.8)))
        let (yaw, pitch): (Float, Float) = switch part.id {
        // The belt and its wheels are on the end of the engine.
        case "drive_belt", "crank_pulley", "water_pump_pulley", "alternator_pulley": (1.05, 0.25)
        case "alternator": (0.35, 0.35)
        case "starter", "exhaust_shield", "radiator", "headlight_left", "sulfate_crust": (-0.25, 0.2)
        case "ground_strap", "gearbox": (-0.7, 0.2)
        case "sediment": (-0.45, 0.12)
        case "fuses", "cell_links", "cell_walls", "acid": (-0.35, 0.75)
        default: (-0.35, 0.48)
        }
        return BatteryCameraView(yaw: yaw, pitch: pitch, zoom: zoom)
    }

    /// Close up on the battery, for looking inside it.
    var insideView: BatteryCameraView {
        guard let radius = Self.bounds["battery"]?.radius else { return .home }
        return BatteryCameraView(yaw: -0.4, pitch: 0.42, zoom: Self.distance / (radius * 4.8))
    }

    // MARK: Frame update

    private func tick(_ rawDelta: Float) {
        guard target.active else { return }
        let dt = min(max(rawDelta, 0), 0.05)
        let instant = target.reduceMotion || !started
        started = true
        func blend(_ rate: Float) -> Float { instant ? 1 : 1 - exp(-rate * dt) }

        let goalFocus = Self.bounds[target.selection?.id ?? (target.inside ? "battery" : "")]?.centre ?? .zero
        yaw += (target.camera.yaw - yaw) * blend(6)
        pitch += (target.camera.pitch - pitch) * blend(6)
        zoom += (target.camera.zoom - zoom) * blend(5)
        focus += (goalFocus - focus) * blend(5)
        pose()

        // Go to the battery first, then open it up.
        if !target.inside {
            opened = false
        } else if abs(zoom / target.camera.zoom - 1) < 0.12, simd_distance(focus, goalFocus) < 0.05 {
            opened = true
        }

        for index in pieces.indices {
            pieces[index].look = look(of: pieces[index])
            pieces[index].opacity += (opacity(of: pieces[index]) - pieces[index].opacity) * blend(8)
        }
        applyLooks()
        placeCallout()
    }

    private func pose() {
        let turn = simd_quatf(angle: pitch, axis: [1, 0, 0]) * simd_quatf(angle: yaw, axis: [0, 1, 0])
        root.orientation = turn
        camera.position = turn.act(focus) + [0, 0, Self.distance * stepBack / zoom]
    }

    private var stepBack: Float {
        guard target.size.width > 0 else { return 1 }
        return max(1, Self.widthToHeight * Float(target.size.height / target.size.width))
    }

    /// Follows the chosen part's label point across the view.
    private func placeCallout() {
        guard let part = target.selection, let anchor = anchors[part.id], target.size.height > 0 else {
            if callout.point != nil { callout.point = nil }
            return
        }
        let seen = root.orientation.act(anchor) - camera.position
        guard seen.z < -0.01 else { callout.point = nil; return }
        let scale = Float(target.size.height / 2) / tan(Self.fieldOfView / 2 * .pi / 180) / -seen.z
        let point = CGPoint(x: target.size.width / 2 + CGFloat(seen.x * scale),
                            y: target.size.height / 2 - CGFloat(seen.y * scale))
        if let old = callout.point, abs(old.x - point.x) < 0.3, abs(old.y - point.y) < 0.3 { return }
        callout.point = point
    }

    /// The chosen part stays solid and everything else turns to glass.
    private func look(of piece: Piece) -> Look {
        let part = piece.part, selection = target.selection
        if opened {
            if part.isAcid { return selection == part ? .seeThrough : .hidden }
            if Self.casing.contains(piece.entity.name) { return .hidden }
            // The acid only makes sense around the plates it covers.
            if selection?.isAcid == true, part.group == .inside { return .solid }
        } else if part.group == .inside {
            return .hidden
        }
        if selection == nil { return .solid }
        return selection == part ? .chosen : .glass
    }

    private func opacity(of piece: Piece) -> Float {
        switch piece.look {
        case .solid, .chosen: 1
        case .seeThrough: Self.seeThroughAcid
        // The body is all around the other parts, so it needs to be the clearest.
        case .glass: piece.part.role == .other ? 0.02 : 0.045
        case .hidden: 0
        }
    }

    private func applyLooks() {
        for index in pieces.indices {
            let piece = pieces[index]

            // Changes over partway through the fade, where it shows least.
            var isGlass = piece.isGlass
            if piece.look == .glass, piece.opacity < 0.5 { isGlass = true }
            if piece.look != .glass, piece.look != .hidden { isGlass = false }
            pieces[index].isGlass = isGlass

            let line = switch piece.look {
            case .chosen, .seeThrough: chosenLine[piece.part.role] ?? solidLine
            case .glass, .hidden: glassLine
            case .solid: solidLine
            }
            if piece.lineLook != piece.look {
                pieces[index].lineLook = piece.look
                piece.outline?.model?.materials = [line]
            }

            guard abs(piece.opacity - piece.shownOpacity) > 0.002 || isGlass != piece.isGlass else { continue }
            pieces[index].shownOpacity = piece.opacity
            piece.entity.isEnabled = piece.opacity > 0.01 && !isGlass
            piece.glass.isEnabled = piece.opacity > 0.01 && isGlass
            piece.outline?.isEnabled = piece.opacity > 0.01
            if piece.opacity > 0.99 {
                piece.entity.components.remove(OpacityComponent.self)
            } else {
                piece.entity.components.set(OpacityComponent(opacity: piece.opacity))
                piece.glass.components.set(OpacityComponent(opacity: piece.opacity))
            }
            // Glass shouldn't throw a solid shadow on the part being shown.
            let casts = piece.opacity > 0.6
            if casts != piece.castsShadow {
                pieces[index].castsShadow = casts
                Self.setCastsShadow(casts, on: piece.entity)
            }
        }
    }

    private static func setCastsShadow(_ casts: Bool, on entity: Entity) {
        if entity.components.has(ModelComponent.self) {
            entity.components.set(DynamicLightShadowComponent(castsShadow: casts))
        }
        entity.children.forEach { setCastsShadow(casts, on: $0) }
    }
}
