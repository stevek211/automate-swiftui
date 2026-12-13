import SwiftUI
import RealityKit
import UIKit

/// A disc brake you can turn with a finger and pull apart with a slider.
/// Every part is built in code, so there are no 3D asset files to ship.
struct BrakeAssembly3DFigure: View {
    var onInteract: () -> Void = {}

    @State private var spread: Double = 0
    @State private var yaw: Float = -0.75
    @State private var pitch: Float = 0.28
    @State private var dragStart: (yaw: Float, pitch: Float)?
    @State private var animation: Task<Void, Never>?
    @State private var scene = BrakeScene()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: AGSpacing.md) {
            RealityView { content in
                content.camera = .virtual
                scene.build(in: content)
                scene.apply(spread: Float(spread), yaw: yaw, pitch: pitch)
            } update: { _ in
                scene.apply(spread: Float(spread), yaw: yaw, pitch: pitch)
            }
            .frame(height: 300)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(rotateGesture)
            .accessibilityElement()
            .accessibilityLabel("Disc brake assembly")
            .accessibilityValue(spread < 0.05 ? "Assembled" : "\(Int(spread * 100)) percent taken apart")

            controls
            legend
        }
        .padding(AGSpacing.cardPadding)
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Color.agCard))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(Color.agBorder, lineWidth: 1))
        .onDisappear { animation?.cancel() }
    }

    // MARK: Controls

    private var controls: some View {
        HStack(spacing: AGSpacing.md) {
            Button(action: togglePlay) {
                Image(systemName: spread > 0.5 ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.theme.card)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.agPrimary))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(spread > 0.5 ? "Put back together" : "Take apart")

            Slider(value: Binding(get: { spread }, set: { newValue in
                animation?.cancel()
                spread = newValue
                onInteract()
            }), in: 0...1)
            .tint(Color.agPrimary)
            .accessibilityLabel("Take apart")
            .accessibilityValue("\(Int(spread * 100)) percent")

            Text(spread < 0.05 ? "Together" : "Apart")
                .font(.quicksand(.semibold, size: 13))
                .foregroundStyle(Color.agForeground)
                .frame(width: 62, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }

    private var legend: some View {
        let items: [(String, Color)] = [
            ("Disc", BrakePart.disc.swiftUIColor), ("Pads", BrakePart.pad.swiftUIColor),
            ("Piston", BrakePart.piston.swiftUIColor), ("Caliper", BrakePart.caliper.swiftUIColor),
            ("Bracket", BrakePart.bracket.swiftUIColor),
        ]
        return HStack(spacing: 10) {
            ForEach(items, id: \.0) { name, color in
                HStack(spacing: 5) {
                    Circle().fill(color).frame(width: 8, height: 8)
                    Text(name)
                        .font(.quicksand(.medium, size: 11))
                        .foregroundStyle(Color.agMutedForeground)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Interaction

    private var rotateGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if dragStart == nil { dragStart = (yaw, pitch); onInteract() }
                guard let start = dragStart else { return }
                yaw = start.yaw + Float(value.translation.width) * 0.012
                pitch = min(1.2, max(-0.6, start.pitch + Float(value.translation.height) * 0.008))
            }
            .onEnded { _ in dragStart = nil }
    }

    private func togglePlay() {
        onInteract()
        animation?.cancel()
        let target: Double = spread > 0.5 ? 0 : 1
        if reduceMotion { spread = target; return }
        let from = spread
        animation = Task { @MainActor in
            let steps = 60
            for i in 1...steps {
                if Task.isCancelled { return }
                let x = Double(i) / Double(steps)
                let eased = x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2
                spread = from + (target - from) * eased
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }
}

// MARK: - Parts and colours

private enum BrakePart {
    case disc, discHat, dark, pad, friction, piston, caliper, bracket

    var swiftUIColor: Color {
        switch self {
        case .disc: Color(red: 0.70, green: 0.72, blue: 0.75)
        case .discHat: Color(red: 0.56, green: 0.58, blue: 0.62)
        case .dark: Color(red: 0.16, green: 0.17, blue: 0.20)
        case .pad: .agTerracotta
        case .friction: Color(red: 0.24, green: 0.24, blue: 0.26)
        case .piston: .agAccent
        case .caliper: .agPrimary
        case .bracket: .agMutedForeground
        }
    }

    var material: PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(swiftUIColor))
        m.roughness = .init(floatLiteral: self == .disc || self == .piston ? 0.35 : 0.6)
        m.metallic = .init(floatLiteral: 0)
        m.faceCulling = .none
        return m
    }
}

/// One movable piece: where it sits assembled, and how far it travels when taken apart.
private struct Movable {
    let entity: Entity
    let home: SIMD3<Float>
    let offset: SIMD3<Float>
}

@MainActor
private final class BrakeScene {
    private let root = Entity()
    private var parts: [Movable] = []
    private var built = false

    func build(in content: RealityViewCameraContent) {
        guard !built else { return }
        built = true

        let camera = PerspectiveCamera()
        camera.camera.fieldOfViewInDegrees = 32
        camera.look(at: [0, 0, 0], from: [0, 0, 0.78], relativeTo: nil)
        content.add(camera)

        let key = DirectionalLight()
        key.light.intensity = 4200
        key.look(at: .zero, from: [0.6, 1.0, 1.0], relativeTo: nil)
        content.add(key)
        let fill = DirectionalLight()
        fill.light.intensity = 1800
        fill.look(at: .zero, from: [-1.0, 0.2, 0.6], relativeTo: nil)
        content.add(fill)
        let rim = DirectionalLight()
        rim.light.intensity = 900
        rim.look(at: .zero, from: [0.2, -0.6, -1.0], relativeTo: nil)
        content.add(rim)

        content.add(root)

        // Disc: two friction rings joined by vanes, plus the raised centre "hat".
        let disc = Entity()
        if let ring = try? BrakeMesh.ring(inner: 0.075, outer: 0.14, thickness: 0.008) {
            for x: Float in [-0.009, 0.009] {
                let plate = ModelEntity(mesh: ring, materials: [BrakePart.disc.material])
                plate.position = [x, 0, 0]
                disc.addChild(plate)
            }
        }
        let vane = MeshResource.generateBox(size: [0.010, 0.058, 0.004])
        for i in 0..<36 {
            let a = Float(i) / 36 * 2 * .pi
            let v = ModelEntity(mesh: vane, materials: [BrakePart.dark.material])
            v.position = [0, cos(a) * 0.1075, sin(a) * 0.1075]
            v.orientation = simd_quatf(angle: a, axis: [1, 0, 0])
            disc.addChild(v)
        }
        let hat = cylinderX(radius: 0.076, length: 0.034, part: .discHat)
        hat.position = [0.026, 0, 0]
        disc.addChild(hat)
        let bore = cylinderX(radius: 0.03, length: 0.004, part: .dark)
        bore.position = [0.044, 0, 0]
        disc.addChild(bore)
        for i in 0..<5 {
            let a = Float(i) / 5 * 2 * .pi
            let hole = cylinderX(radius: 0.0075, length: 0.004, part: .dark)
            hole.position = [0.044, cos(a) * 0.05, sin(a) * 0.05]
            disc.addChild(hole)
        }
        add(disc, home: .zero, offset: .zero)

        // Pads: steel backing plate plus friction block, one each side of the disc.
        for side: Float in [-1, 1] {
            let pad = Entity()
            let block = ModelEntity(mesh: .generateBox(size: [0.010, 0.048, 0.086], cornerRadius: 0.004),
                                    materials: [BrakePart.friction.material])
            block.position = [side * 0.018, 0, 0]
            let backing = ModelEntity(mesh: .generateBox(size: [0.004, 0.058, 0.1], cornerRadius: 0.003),
                                      materials: [BrakePart.pad.material])
            backing.position = [side * 0.025, 0.002, 0]
            pad.addChild(block)
            pad.addChild(backing)
            add(pad, home: [0, 0.106, 0], offset: [side * 0.075, 0, 0])
        }

        // Piston: sits in the caliper behind the inner pad.
        let piston = cylinderX(radius: 0.021, length: 0.03, part: .piston)
        add(piston, home: [-0.041, 0.106, 0], offset: [-0.115, 0, 0])

        // Caliper: inner housing, outer fingers and the bridge over the top of the disc.
        let caliper = Entity()
        let housing = ModelEntity(mesh: .generateBox(size: [0.040, 0.082, 0.11], cornerRadius: 0.01),
                                  materials: [BrakePart.caliper.material])
        housing.position = [-0.047, 0.11, 0]
        let fingers = ModelEntity(mesh: .generateBox(size: [0.016, 0.07, 0.1], cornerRadius: 0.006),
                                  materials: [BrakePart.caliper.material])
        fingers.position = [0.036, 0.112, 0]
        let bridge = ModelEntity(mesh: .generateBox(size: [0.1, 0.02, 0.1], cornerRadius: 0.006),
                                 materials: [BrakePart.caliper.material])
        bridge.position = [-0.01, 0.152, 0]
        let bleed = cylinderY(radius: 0.004, length: 0.016, part: .bracket)
        bleed.position = [-0.055, 0.157, 0.035]
        for e in [housing, fingers, bridge, bleed] { caliper.addChild(e) }
        add(caliper, home: .zero, offset: [-0.03, 0.15, 0])

        // Slide pins: bolt the caliper to the bracket and let it float sideways.
        for z: Float in [-0.068, 0.068] {
            let pin = cylinderX(radius: 0.006, length: 0.07, part: .bracket)
            add(pin, home: [-0.05, 0.12, z], offset: [-0.1, 0.15, 0])
        }

        // Bracket: bolts to the car behind the caliper.
        let bracket = Entity()
        let base = ModelEntity(mesh: .generateBox(size: [0.014, 0.03, 0.17], cornerRadius: 0.006),
                               materials: [BrakePart.bracket.material])
        base.position = [-0.078, 0.07, 0]
        let ears = MeshResource.generateBox(size: [0.014, 0.05, 0.022], cornerRadius: 0.005)
        bracket.addChild(base)
        for z: Float in [-0.072, 0.072] {
            let ear = ModelEntity(mesh: ears, materials: [BrakePart.bracket.material])
            ear.position = [-0.078, 0.1, z]
            bracket.addChild(ear)
        }
        add(bracket, home: .zero, offset: [-0.06, -0.11, 0])
    }

    func apply(spread: Float, yaw: Float, pitch: Float) {
        let t = max(0, min(1, spread))
        for p in parts { p.entity.position = p.home + p.offset * t }
        // Keep the whole thing roughly centred as it spreads out.
        let centre = SIMD3<Float>(0.03 * t, -0.04 - 0.03 * t, 0)
        root.orientation = simd_quatf(angle: pitch, axis: [1, 0, 0]) * simd_quatf(angle: yaw, axis: [0, 1, 0])
        root.position = root.orientation.act(centre)
        let s: Float = 1 - 0.18 * t
        root.scale = [s, s, s]
    }

    private func add(_ entity: Entity, home: SIMD3<Float>, offset: SIMD3<Float>) {
        root.addChild(entity)
        parts.append(Movable(entity: entity, home: home, offset: offset))
    }

    private func cylinderX(radius: Float, length: Float, part: BrakePart) -> ModelEntity {
        let e = ModelEntity(mesh: .generateCylinder(height: length, radius: radius), materials: [part.material])
        let holder = ModelEntity()
        e.orientation = simd_quatf(angle: .pi / 2, axis: [0, 0, 1])
        holder.addChild(e)
        return holder
    }

    private func cylinderY(radius: Float, length: Float, part: BrakePart) -> ModelEntity {
        ModelEntity(mesh: .generateCylinder(height: length, radius: radius), materials: [part.material])
    }
}

// MARK: - Custom meshes

private enum BrakeMesh {
    /// A flat ring (washer) whose axis is X: the friction face of a brake disc.
    static func ring(inner r0: Float, outer r1: Float, thickness h: Float, segments n: Int = 96) throws -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []

        func point(_ a: Float, _ r: Float, _ x: Float) -> SIMD3<Float> { [x, cos(a) * r, sin(a) * r] }
        func radial(_ a: Float) -> SIMD3<Float> { [0, cos(a), sin(a)] }

        /// Adds a strip of quads between two loops that share an angle per column.
        func strip(_ make: (Float) -> (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)) {
            let start = UInt32(positions.count)
            for i in 0...n {
                let a = Float(i) / Float(n) * 2 * .pi
                let (p0, p1, normal) = make(a)
                positions += [p0, p1]
                normals += [normal, normal]
            }
            for i in 0..<UInt32(n) {
                let a = start + i * 2
                indices += [a, a + 1, a + 2, a + 1, a + 3, a + 2]
            }
        }

        strip { a in (point(a, r0, h / 2), point(a, r1, h / 2), [1, 0, 0]) }      // front face
        strip { a in (point(a, r1, -h / 2), point(a, r0, -h / 2), [-1, 0, 0]) }   // back face
        strip { a in (point(a, r1, h / 2), point(a, r1, -h / 2), radial(a)) }      // outer edge
        strip { a in (point(a, r0, -h / 2), point(a, r0, h / 2), -radial(a)) }     // inner edge

        var descriptor = MeshDescriptor(name: "ring")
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
