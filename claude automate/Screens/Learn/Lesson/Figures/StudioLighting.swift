import Foundation
import RealityKit
import UIKit
import simd

/// Product-photo lighting for the lesson's 3D models: large softboxes that reflect in metal
/// and paint, plus one key light that casts soft shadows from part to part.
///
/// The lights stay still while the model turns, so highlights glide over it like a part
/// being turned in the hand.
@MainActor
enum StudioLighting {
    /// Lights everything under `subject`. `radius` is the model's rough size in metres.
    static func make(for subject: Entity, radius: Float) async -> [Entity] {
        let key = DirectionalLight()
        key.light.intensity = 2300
        key.light.color = .init(red: 1, green: 0.975, blue: 0.94, alpha: 1)
        key.shadow = DirectionalLightComponent.Shadow(
            shadowProjection: .fixed(zNear: 0.01, zFar: radius * 8, orthographicScale: radius * 1.25),
            // Each shadow pixel covers more of a bigger model, so it needs more slack.
            depthBias: 1.5 * max(1, radius / 0.2)
        )
        key.look(at: .zero, from: simd_normalize([-0.55, 1.15, 0.95]) * radius * 4, relativeTo: nil)

        let rim = DirectionalLight()
        rim.light.intensity = 900
        rim.light.color = .init(red: 0.88, green: 0.94, blue: 1, alpha: 1)
        rim.look(at: .zero, from: [0.9, 0.35, -0.6], relativeTo: nil)

        let surroundings = Entity()
        if let image = softboxes(),
           let environment = try? await EnvironmentResource(equirectangular: image, withName: "studio") {
            surroundings.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: 0.35))
            subject.components.set(ImageBasedLightReceiverComponent(imageBasedLight: surroundings))
        }
        return [key, rim, surroundings]
    }

    // MARK: Reflections

    private struct Softbox {
        var direction: SIMD3<Float>
        /// Half width and half height, as tangents of the angle they span.
        var size: SIMD2<Float>
        var softness: Float
        var brightness: Float
        var tint: SIMD3<Float> = [1, 1, 1]
    }

    /// A 360-degree picture of a photo studio, drawn in code: a pale room, a darker floor,
    /// and glowing panels brighter than white so highlights keep their punch.
    private static func softboxes() -> CGImage? {
        let boxes = [
            Softbox(direction: [-0.75, 0.75, 0.75], size: [0.55, 0.38], softness: 0.16, brightness: 5.5, tint: [1, 0.98, 0.95]),
            Softbox(direction: [1.0, 0.25, 0.55], size: [0.16, 0.85], softness: 0.10, brightness: 4.0, tint: [0.95, 0.98, 1]),
            Softbox(direction: [0.1, 1.0, -0.2], size: [0.8, 0.45], softness: 0.3, brightness: 1.6),
            Softbox(direction: [0.35, 0.05, 1.0], size: [0.9, 0.6], softness: 0.45, brightness: 0.75),
            Softbox(direction: [-1.0, 0.1, -0.35], size: [0.14, 0.8], softness: 0.12, brightness: 3.0, tint: [0.95, 0.98, 1]),
        ]
        let width = 256, height = 128
        var pixels = [Float](repeating: 1, count: width * height * 4)
        for y in 0..<height {
            let polar = (Float(y) + 0.5) / Float(height) * .pi
            for x in 0..<width {
                let around = (Float(x) + 0.5) / Float(width) * 2 * .pi
                let d = SIMD3<Float>(sin(polar) * -sin(around), cos(polar), sin(polar) * -cos(around)) * [1, 1, -1]
                let up = d.y * 0.5 + 0.5
                var light = SIMD3<Float>(0.36, 0.37, 0.39) + SIMD3<Float>(0.30, 0.31, 0.32) * smooth(up, 0.25, 0.85)
                for box in boxes {
                    let axis = simd_normalize(box.direction)
                    let facing = simd_dot(d, axis)
                    guard facing > 0.05 else { continue }
                    let side = simd_normalize(simd_cross([0, 1, 0], axis))
                    let above = simd_cross(axis, side)
                    let u = abs(simd_dot(d, side) / facing), v = abs(simd_dot(d, above) / facing)
                    let glow = (1 - smooth(u, box.size.x - box.softness, box.size.x + box.softness))
                        * (1 - smooth(v, box.size.y - box.softness, box.size.y + box.softness))
                    light += box.tint * box.brightness * glow
                }
                let i = (y * width + x) * 4
                pixels[i] = light.x; pixels[i + 1] = light.y; pixels[i + 2] = light.z
            }
        }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue
            | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB),
              let provider = CGDataProvider(data: pixels.withUnsafeBytes { Data($0) } as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 32, bitsPerPixel: 128, bytesPerRow: width * 16,
                       space: space, bitmapInfo: info, provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func smooth(_ x: Float, _ a: Float, _ b: Float) -> Float {
        let t = min(1, max(0, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }
}
