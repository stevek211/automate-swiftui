import Foundation
import RealityKit
import simd

/// The sculpted parts in BrakeParts.bin, or in SuspensionParts.bin, which has the same layout.
/// `tools/brake-model/bake_brake.py` and `tools/suspension-model/bake_suspension.py` make the
/// files; the first documents their layout.
///
/// Texture coordinates carry shading data rather than a picture: x is ambient occlusion
/// (0 = buried in a corner, 1 = fully open) and y is the distance from the disc's axis.
/// `SculptedFinish` and `BrakeMaterials` turn both into soft contact shading and the disc's machined finish.
nonisolated struct BrakePartsFile {
    private var descriptors: [String: MeshDescriptor] = [:]

    /// Radii, in metres, that map to 0 and 1 in the y texture coordinate.
    static let radiusRange: ClosedRange<Float> = 0.076...0.140

    static func load(_ resource: String = "BrakeParts") async -> BrakePartsFile? {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "bin") else { return nil }
        return await Task.detached(priority: .userInitiated) {
            (try? Data(contentsOf: url)).flatMap(BrakePartsFile.init(data:))
        }.value
    }

    @MainActor func mesh(_ name: String) async -> MeshResource? {
        guard let descriptor = descriptors[name] else { return nil }
        return try? await MeshResource(from: [descriptor])
    }

    init?(data: Data) {
        let bytes = [UInt8](data)
        var offset = 0
        func read<T>(_ count: Int, as _: T.Type) -> [T]? {
            let size = count * MemoryLayout<T>.size
            guard count >= 0, offset + size <= bytes.count else { return nil }
            defer { offset += size }
            return [T](unsafeUninitializedCapacity: count) { buffer, filled in
                bytes.withUnsafeBytes { UnsafeMutableRawBufferPointer(buffer).copyMemory(from: UnsafeRawBufferPointer(rebasing: $0[offset..<offset + size])) }
                filled = count
            }
        }

        guard read(4, as: UInt8.self) == Array("BRK1".utf8), let partCount = read(1, as: UInt32.self)?[0] else { return nil }
        for _ in 0..<partCount {
            guard let rawName = read(16, as: UInt8.self),
                  let counts = read(2, as: UInt32.self),
                  let bounds = read(6, as: Float.self),
                  let p = read(Int(counts[0]) * 3, as: UInt16.self),
                  let n = read(Int(counts[0]) * 3, as: Int8.self),
                  let open = read(Int(counts[0]), as: UInt8.self),
                  let indices = read(Int(counts[1]), as: UInt16.self) else { return nil }
            offset = (offset + 3) & ~3

            let low = SIMD3(bounds[0], bounds[1], bounds[2]), size = SIMD3(bounds[3], bounds[4], bounds[5])
            var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
            var tangents: [SIMD3<Float>] = [], bitangents: [SIMD3<Float>] = []
            var coordinates: [SIMD2<Float>] = []
            let range = Self.radiusRange
            for i in 0..<Int(counts[0]) {
                let position = low + SIMD3(Float(p[i * 3]), Float(p[i * 3 + 1]), Float(p[i * 3 + 2])) / 65535 * size
                let normal = simd_normalize(SIMD3(Float(n[i * 3]), Float(n[i * 3 + 1]), Float(n[i * 3 + 2])))
                // Tangents run around the axis, the way a lathe cuts, for the disc's brushed highlights.
                var around = SIMD3<Float>(0, -position.z, position.y)
                around -= normal * simd_dot(around, normal)
                if simd_length(around) < 1e-5 { around = simd_cross(normal, abs(normal.x) > 0.9 ? [0, 1, 0] : [1, 0, 0]) }
                let tangent = simd_normalize(around)
                positions.append(position)
                normals.append(normal)
                tangents.append(tangent)
                bitangents.append(simd_cross(normal, tangent))
                let radius = simd_length(SIMD2(position.y, position.z))
                // Stay between the middles of the strip's first and last pixels, or it wraps
                // round and open surfaces pick up some of the dark end.
                let strip = Float(SculptedFinish.shades)
                coordinates.append([(Float(open[i]) / 255 * (strip - 1) + 0.5) / strip,
                                    min(1, max(0, (radius - range.lowerBound) / (range.upperBound - range.lowerBound)))])
            }

            let name = String(decoding: rawName.prefix { $0 != 0 }, as: UTF8.self)
            var descriptor = MeshDescriptor(name: name)
            descriptor.positions = MeshBuffer(positions)
            descriptor.normals = MeshBuffer(normals)
            descriptor.tangents = MeshBuffer(tangents)
            descriptor.bitangents = MeshBuffer(bitangents)
            descriptor.textureCoordinates = MeshBuffer(coordinates)
            descriptor.primitives = .triangles(indices.map(UInt32.init))
            descriptors[name] = descriptor
        }
    }
}
