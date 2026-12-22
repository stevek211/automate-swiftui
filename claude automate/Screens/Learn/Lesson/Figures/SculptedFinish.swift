import RealityKit
import SwiftUI
import UIKit
import simd

/// Paint, metal and rubber for the sculpted parts loaded by `BrakePartsFile`. Every finish
/// darkens where the baked shading says a surface closes in on its neighbours.
@MainActor
struct SculptedFinish {
    /// Pixels in the strip that turns baked occlusion into shading.
    nonisolated static let shades = 64

    private let contact = Self.texture(across: Self.shades, semantic: .color, Self.contact)
    private let occlusion = Self.texture(across: Self.shades, semantic: .raw) { open in SIMD3(repeating: open) }

    func callAsFunction(_ color: Color, roughness: Float, metallic: Float = 0, coat: Float = 0,
                        baked: Bool = true) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(color), texture: baked ? contact.map { .init($0) } : nil)
        m.roughness = .init(floatLiteral: roughness)
        m.metallic = .init(floatLiteral: metallic)
        if baked, let occlusion { m.ambientOcclusion = .init(texture: .init(occlusion)) }
        if coat > 0 {
            m.clearcoat = .init(floatLiteral: coat)
            m.clearcoatRoughness = .init(floatLiteral: 0.18)
        }
        return m
    }

    /// How dark a surface gets as it closes in on its neighbours.
    nonisolated static func contact(_ open: Float) -> SIMD3<Float> {
        let t = pow(open, 0.8)
        return SIMD3(0.30, 0.31, 0.35) * (1 - t) + SIMD3(1, 1, 1) * t
    }

    /// A small texture made by multiplying a colour that varies across it (occlusion) by a
    /// brightness that varies down it (for the brake disc, distance from its axis).
    static func texture(across width: Int = 1, down height: Int = 1, semantic: TextureResource.Semantic,
                        _ color: (Float) -> SIMD3<Float>, _ brightness: (Float) -> Float = { _ in 1 }) -> TextureResource? {
        let columns = (0..<width).map { color((Float($0) + 0.5) / Float(width)) }
        // Row 0 is the top of the image, where the y texture coordinate is 1.
        let rows = (0..<height).map { brightness(1 - (Float($0) + 0.5) / Float(height)) }
        return texture(width: width, height: height, semantic: semantic) { x, y in columns[x] * rows[y] }
    }

    static func texture(width: Int, height: Int, semantic: TextureResource.Semantic,
                        pixel: (Int, Int) -> SIMD3<Float>) -> TextureResource? {
        var bytes = [UInt8]()
        bytes.reserveCapacity(width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let c = simd_clamp(pixel(x, y), .zero, .one) * 255
                bytes += [UInt8(c.x), UInt8(c.y), UInt8(c.z), 255]
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return try? TextureResource(image: image, options: .init(semantic: semantic, mipmapsMode: .allocateAndGenerateAll))
    }
}
