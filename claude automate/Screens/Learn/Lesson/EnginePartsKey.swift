import SwiftUI

// MARK: - Engine parts

enum EnginePart: CaseIterable, LessonPart {
    // In the order the key shows them, roughly top of the engine to bottom.
    case intakeValve, exhaustValve, camshafts, sparkPlug
    case piston, rod, crankshaft, cylinder

    var title: String {
        switch self {
        case .intakeValve: "Intake valve"
        case .exhaustValve: "Exhaust valve"
        case .camshafts: "Camshafts"
        case .sparkPlug: "Spark plug"
        case .piston: "Piston"
        case .rod: "Connecting rod"
        case .crankshaft: "Crankshaft"
        case .cylinder: "Cylinder"
        }
    }

    /// The moving basics, for figures drawn without the top of the engine.
    static let basics: [EnginePart] = [.piston, .cylinder, .rod, .crankshaft]

    var detail: String {
        switch self {
        case .intakeValve: "Opens to let fresh air and fuel into the cylinder."
        case .exhaustValve: "Opens to let burned gases escape."
        case .camshafts: "Rotating shafts that control when the valves open and close."
        case .sparkPlug: "Creates the tiny spark that lights the air and fuel."
        case .piston: "Moves up and down inside the engine to help create power."
        case .rod: "Connects the piston to the crankshaft and passes its movement along."
        case .crankshaft: "Turns the piston's up-and-down movement into spinning motion."
        case .cylinder: "The hollow space where the piston moves."
        }
    }

    /// Crank angle at which the part's little picture is drawn. Each valve is
    /// caught open, when its colour is strongest.
    fileprivate var pictureAngle: Double {
        switch self {
        case .intakeValve: 98
        case .exhaustValve: 622
        case .rod: 55
        default: 450
        }
    }
}

// MARK: - Picture

/// One part cut out of the engine drawing and scaled to fit.
struct EnginePartPicture: View {
    let part: EnginePart

    var body: some View {
        Canvas { ctx, size in
            var area = EngineArtwork.bounds(of: part, angle: part.pictureAngle)
            if part == .rod { area = area.union(area.offsetBy(dx: 0, dy: 38)) }
            let scale = min(size.width / area.width, size.height / area.height) * 0.96
            let frame = EngineFrame(
                origin: CGPoint(x: size.width / 2 - area.midX * scale, y: size.height / 2 + area.midY * scale),
                scale: scale
            )
            EngineArtwork.drawPart(part, ctx, frame, angle: part.pictureAngle)
        }
        .accessibilityHidden(true)
    }
}
