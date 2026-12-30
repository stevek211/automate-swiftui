import Foundation
import Metal
import RealityKit
import UIKit
import simd

/// Thin line drawings for the battery model: the edges of each part, and the floor grid.
/// RealityKit can't outline a mesh by itself, so the edges are worked out from its triangles.
@MainActor
enum BatteryLineArt {
    /// A mesh's triangles, placed in the model's space.
    struct Surface: Sendable {
        var positions: [SIMD3<Float>]
        var triangles: [UInt32]
    }

    /// The triangles of every mesh under an entity.
    static func surfaces(of entity: Entity, relativeTo space: Entity) -> [Surface] {
        var found: [Surface] = []
        if let contents = entity.components[ModelComponent.self]?.mesh.contents {
            let place = entity.transformMatrix(relativeTo: space)
            func add(_ model: MeshResource.Model, _ matrix: float4x4) {
                for part in model.parts {
                    guard let triangles = part.triangleIndices?.elements else { continue }
                    let positions = part.positions.elements.map { p -> SIMD3<Float> in
                        let q = matrix * SIMD4(p, 1)
                        return [q.x, q.y, q.z]
                    }
                    found.append(Surface(positions: positions, triangles: triangles))
                }
            }
            if contents.instances.isEmpty {
                contents.models.forEach { add($0, place) }
            } else {
                for instance in contents.instances {
                    if let model = contents.models[instance.model] { add(model, place * instance.transform) }
                }
            }
        }
        for child in entity.children { found += surfaces(of: child, relativeTo: space) }
        return found
    }

    /// Pairs of points along every crease and open border, lifted slightly off the surface so
    /// the line doesn't flicker against it.
    nonisolated static func edges(of surfaces: [Surface]) -> [SIMD3<Float>] {
        struct Edge: Hashable { var a: Int32, b: Int32 }
        struct Sides { var first: SIMD3<Float>, second: SIMD3<Float>? = nil, isCrease = false }

        let creaseCosine: Float = cos(32 * .pi / 180)
        let lift: Float = 0.0004
        var lines: [SIMD3<Float>] = []
        for surface in surfaces {
            // Corners are stored once per face, so join the ones in the same place.
            var known: [SIMD3<Int32>: Int32] = [:]
            var points: [SIMD3<Float>] = []
            let joined = surface.positions.map { p -> Int32 in
                let key = SIMD3<Int32>(Int32((p.x * 20_000).rounded()), Int32((p.y * 20_000).rounded()), Int32((p.z * 20_000).rounded()))
                if let index = known[key] { return index }
                known[key] = Int32(points.count)
                points.append(p)
                return Int32(points.count - 1)
            }
            var sides: [Edge: Sides] = [:]
            for t in stride(from: 0, to: surface.triangles.count - 2, by: 3) {
                let corner = (0..<3).map { joined[Int(surface.triangles[t + $0])] }
                let cross = simd_cross(points[Int(corner[1])] - points[Int(corner[0])], points[Int(corner[2])] - points[Int(corner[0])])
                let size = simd_length(cross)
                guard size > 1e-12 else { continue }
                let normal = cross / size
                for i in 0..<3 {
                    let a = corner[i], b = corner[(i + 1) % 3]
                    let edge = Edge(a: min(a, b), b: max(a, b))
                    if var side = sides[edge] {
                        if side.second == nil { side.second = normal }
                        if simd_dot(side.first, normal) < creaseCosine { side.isCrease = true }
                        sides[edge] = side
                    } else {
                        sides[edge] = Sides(first: normal)
                    }
                }
            }
            for (edge, side) in sides where side.isCrease || side.second == nil {
                let out = side.first + (side.second ?? .zero)
                let offset = simd_length(out) > 0.01 ? simd_normalize(out) * lift : .zero
                lines.append(points[Int(edge.a)] + offset)
                lines.append(points[Int(edge.b)] + offset)
            }
        }
        return lines
    }

    /// Draws pairs of points as hairlines.
    static func entity(lines: [SIMD3<Float>], material: UnlitMaterial) -> ModelEntity? {
        guard !lines.isEmpty else { return nil }
        let stride = MemoryLayout<SIMD3<Float>>.stride
        var descriptor = LowLevelMesh.Descriptor()
        descriptor.vertexCapacity = lines.count
        descriptor.vertexAttributes = [.init(semantic: .position, format: .float3, offset: 0)]
        descriptor.vertexLayouts = [.init(bufferIndex: 0, bufferStride: stride)]
        descriptor.indexCapacity = lines.count
        descriptor.indexType = .uint32
        guard let mesh = try? LowLevelMesh(descriptor: descriptor) else { return nil }
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { buffer in
            lines.withUnsafeBytes { buffer.copyMemory(from: $0) }
        }
        mesh.withUnsafeMutableIndices { buffer in
            let indices = buffer.bindMemory(to: UInt32.self)
            for i in lines.indices { indices[i] = UInt32(i) }
        }
        var box = BoundingBox()
        lines.forEach { box.formUnion($0) }
        mesh.parts.replaceAll([.init(indexCount: lines.count, topology: .line, bounds: box)])
        guard let resource = try? MeshResource(from: mesh) else { return nil }
        let entity = ModelEntity(mesh: resource, materials: [material])
        entity.components.set(DynamicLightShadowComponent(castsShadow: false))
        return entity
    }

    /// A floor grid that fades out with distance.
    static func grid(at height: Float) -> Entity {
        let grid = Entity()
        let step: Float = 0.1, reach = 26, rings = 6
        var minor = Array(repeating: [SIMD3<Float>](), count: rings), major = minor
        for i in -reach...reach {
            for j in -reach..<reach {
                let across = Float(i) * step, from = Float(j) * step, to = from + step
                let ring = Int(simd_length(SIMD2(across, from + step / 2)) / (Float(reach) * step) * Float(rings))
                guard ring < rings else { continue }
                let pair: [SIMD3<Float>] = [[across, height, from], [across, height, to], [from, height, across], [to, height, across]]
                if i.isMultiple(of: 5) { major[ring] += pair } else { minor[ring] += pair }
            }
        }
        for ring in 0..<rings {
            let fade = 1 - Float(ring) / Float(rings)
            for (lines, strength) in [(minor[ring], Float(0.13)), (major[ring], Float(0.3))] {
                if let entity = entity(lines: lines, material: line(.white, opacity: strength * fade)) { grid.addChild(entity) }
            }
        }
        return grid
    }

    static func line(_ color: UnlitMaterial.Color, opacity: Float) -> UnlitMaterial {
        var material = UnlitMaterial(color: color)
        material.blending = .transparent(opacity: .init(floatLiteral: opacity))
        return material
    }
}
