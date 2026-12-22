import RealityKit
import Metal
import simd

/// Mesh builders for the 3D suspension. Everything is generated in code with smooth,
/// rounded edges so the parts read as soft, premium illustrations rather than raw primitives.
enum StrutMesh {
    // MARK: Profiles

    /// Points of a circular arc in a (radius, height) profile.
    static func arc(centre: SIMD2<Float>, radius: Float, from a0: Float, to a1: Float, steps: Int = 6) -> [SIMD2<Float>] {
        (0...steps).map { i in
            let a = a0 + (a1 - a0) * Float(i) / Float(steps)
            return centre + radius * SIMD2(cos(a), sin(a))
        }
    }

    /// A solid cylinder from `y0` to `y1` with rounded top and bottom edges.
    static func roundedCylinderProfile(radius r: Float, from y0: Float, to y1: Float, bevel: Float) -> [SIMD2<Float>] {
        let b = min(bevel, r * 0.9, (y1 - y0) * 0.45)
        return [SIMD2(0, y0)]
            + arc(centre: [r - b, y0 + b], radius: b, from: -.pi / 2, to: 0)
            + arc(centre: [r - b, y1 - b], radius: b, from: 0, to: .pi / 2)
            + [SIMD2(0, y1)]
    }

    // MARK: Lathe

    /// Spins a (radius, height) profile around the Y axis. Normals follow the profile so
    /// rounded edges shade smoothly. A closed profile joins its last point back to the first.
    static func lathe(_ profile: [SIMD2<Float>], closed: Bool = false, segments: Int = 48) throws -> MeshResource {
        let points = closed ? profile + [profile[0]] : profile
        let n = points.count
        var profileNormals: [SIMD2<Float>] = []
        for i in 0..<n {
            let next = closed && i == n - 1 ? points[1] : points[min(i + 1, n - 1)]
            let previous = closed && i == 0 ? points[n - 2] : points[max(i - 1, 0)]
            var t = next - previous
            if simd_length(t) < 1e-7 { t = [0, 1] }
            t = simd_normalize(t)
            profileNormals.append([t.y, -t.x])
        }

        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for j in 0...segments {
            let a = Float(j) / Float(segments) * 2 * .pi
            let c = cos(a), s = sin(a)
            for i in 0..<n {
                positions.append([points[i].x * c, points[i].y, points[i].x * s])
                normals.append([profileNormals[i].x * c, profileNormals[i].y, profileNormals[i].x * s])
            }
        }
        for j in 0..<segments {
            for i in 0..<(n - 1) {
                let a = UInt32(j * n + i), b = UInt32((j + 1) * n + i)
                indices += [a, a + 1, b, a + 1, b + 1, b]
            }
        }
        return try mesh(positions, normals, indices, name: "lathe")
    }

    // MARK: Extrusion

    /// A hump whose cross-section `height(z)` is pushed along X: the speed bump.
    static func hump(halfLength a: Float, height h: Float, from x0: Float, to x1: Float, steps: Int = 40) throws -> MeshResource {
        func y(_ z: Float) -> Float { let c = cos(.pi * z / (2 * a)); return h * c * c }
        let zs = (0...steps).map { -a + 2 * a * Float($0) / Float(steps) }

        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []

        // Top surface.
        for z in zs {
            let slope = -h * .pi / (2 * a) * sin(.pi * z / a)
            let normal = simd_normalize(SIMD3<Float>(0, 1, -slope))
            positions += [[x0, y(z), z], [x1, y(z), z]]
            normals += [normal, normal]
        }
        for i in 0..<UInt32(steps) {
            let a = i * 2
            indices += [a, a + 2, a + 1, a + 1, a + 2, a + 3]
        }
        // End caps.
        for (x, nx) in [(x0, Float(-1)), (x1, Float(1))] {
            let start = UInt32(positions.count)
            for z in zs {
                positions += [[x, 0, z], [x, y(z), z]]
                normals += [[nx, 0, 0], [nx, 0, 0]]
            }
            for i in 0..<UInt32(steps) {
                let a = start + i * 2
                indices += nx > 0 ? [a, a + 1, a + 3, a, a + 3, a + 2] : [a, a + 3, a + 1, a, a + 2, a + 3]
            }
        }
        return try mesh(positions, normals, indices, name: "hump")
    }

    static func mesh(_ positions: [SIMD3<Float>], _ normals: [SIMD3<Float>], _ indices: [UInt32], name: String) throws -> MeshResource {
        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.primitives = .triangles(indices)
        return try MeshResource.generate(from: [descriptor])
    }
}

/// A coil spring whose length can change every frame. It is rebuilt in place so the wire
/// keeps the same thickness however far the spring is squashed, which scaling could not do.
@MainActor
final class CoilSpringMesh {
    struct Vertex {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
    }

    /// How much each step along the wire climbs: little in the flat end turns that sit on the
    /// seats, more in the open turns between them. `climb` is the running total, 0 to 1.
    private let slope: [Float]
    private let climb: [Float]

    let turns: Float
    let coilRadius: Float
    let wireRadius: Float
    let resource: MeshResource

    private let lowLevel: LowLevelMesh
    private let along: Int
    private let around: Int
    private var builtLength: Float = -1

    /// Shortest length before neighbouring turns would touch.
    var solidLength: Float { turns * 2 * wireRadius }

    init(turns: Float = 6, coilRadius: Float, wireRadius: Float, length: Float) throws {
        self.turns = turns
        self.coilRadius = coilRadius
        self.wireRadius = wireRadius
        along = Int(turns * 56)
        around = 14
        let along = along
        let weights = (0...along).map { i -> Float in
            let turn = Float(i) / Float(along) * turns
            let t = min(1, max(0, (min(turn, turns - turn) - 0.35) / 0.8))
            return t * t * (3 - 2 * t)
        }
        var total: Float = 0
        var sums: [Float] = [0]
        for i in 1...along { total += (weights[i] + weights[i - 1]) / 2; sums.append(total) }
        slope = weights.map { $0 / total * Float(along) }
        climb = sums.map { $0 / total }

        let ringCount = along + 1
        let vertexCount = ringCount * (around + 1) + 2 * (around + 2)
        let indexCount = along * around * 6 + 2 * around * 3

        var descriptor = LowLevelMesh.Descriptor()
        descriptor.vertexCapacity = vertexCount
        descriptor.indexCapacity = indexCount
        descriptor.vertexAttributes = [
            .init(semantic: .position, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.position)!),
            .init(semantic: .normal, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.normal)!),
        ]
        descriptor.vertexLayouts = [.init(bufferIndex: 0, bufferStride: MemoryLayout<Vertex>.stride)]
        descriptor.indexType = .uint32
        lowLevel = try LowLevelMesh(descriptor: descriptor)

        // The triangles never change, only where the vertices sit.
        let around = around
        lowLevel.withUnsafeMutableIndices { raw in
            let idx = raw.bindMemory(to: UInt32.self)
            var k = 0
            let ring = UInt32(around + 1)
            for i in 0..<UInt32(along) {
                for j in 0..<UInt32(around) {
                    let a = i * ring + j, b = a + ring
                    idx[k] = a; idx[k + 1] = b; idx[k + 2] = a + 1
                    idx[k + 3] = a + 1; idx[k + 4] = b; idx[k + 5] = b + 1
                    k += 6
                }
            }
            // Round caps on the two cut ends of the wire.
            var base = UInt32(ringCount) * ring
            for _ in 0..<2 {
                for j in 0..<UInt32(around) {
                    idx[k] = base; idx[k + 1] = base + 1 + j; idx[k + 2] = base + 2 + j
                    k += 3
                }
                base += UInt32(around + 2)
            }
        }
        resource = try MeshResource(from: lowLevel)
        update(length: length)
    }

    /// Lays the wire out as a helix from height 0 to `length` along +Y.
    func update(length rawLength: Float) {
        let length = max(rawLength, solidLength + 0.002)
        guard abs(length - builtLength) > 0.00002 else { return }
        builtLength = length

        let R = coilRadius, r = wireRadius
        let around = around, along = along, turns = turns
        let total = turns * 2 * .pi
        // Neighbouring turns never get closer than touching; the rest of the height is shared
        // out by `climb`.
        let tight = 2 * r * turns, open = length - tight
        let slope = slope, climb = climb
        lowLevel.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let v = raw.bindMemory(to: Vertex.self)
            var k = 0
            func frame(_ i: Int) -> (centre: SIMD3<Float>, tangent: SIMD3<Float>, side: SIMD3<Float>, up: SIMD3<Float>) {
                let u = Float(i) / Float(along), phi = total * u
                let rise = (tight + open * slope[i]) / total
                let centre = SIMD3<Float>(R * cos(phi), tight * u + open * climb[i], R * sin(phi))
                let tangent = simd_normalize(SIMD3<Float>(-R * sin(phi), rise, R * cos(phi)))
                let side = SIMD3<Float>(cos(phi), 0, sin(phi))
                return (centre, tangent, side, simd_cross(tangent, side))
            }
            for i in 0...along {
                let f = frame(i)
                for j in 0...around {
                    let a = Float(j) / Float(around) * 2 * .pi
                    let n = cos(a) * f.side + sin(a) * f.up
                    v[k] = Vertex(position: f.centre + n * r, normal: n)
                    k += 1
                }
            }
            for (i, sign) in [(0, Float(-1)), (along, Float(1))] {
                let f = frame(i)
                let n = f.tangent * sign
                v[k] = Vertex(position: f.centre, normal: n); k += 1
                for j in 0...around {
                    let a = Float(j) / Float(around) * 2 * .pi * -sign
                    v[k] = Vertex(position: f.centre + (cos(a) * f.side + sin(a) * f.up) * r, normal: n)
                    k += 1
                }
            }
        }
        let pad = R + r
        let bounds = BoundingBox(min: [-pad, -r, -pad], max: [pad, length + r, pad])
        lowLevel.parts.replaceAll([
            LowLevelMesh.Part(indexOffset: 0, indexCount: lowLevel.descriptor.indexCapacity,
                              topology: .triangle, materialIndex: 0, bounds: bounds),
        ])
    }
}
