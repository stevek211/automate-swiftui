import Foundation

// MARK: - Engine kinematics
//
// Pure math behind every figure in the "How an engine works" lesson, so all of
// them agree with each other. Angles are crank degrees over one four-stroke
// cycle (0–720°): 0° is top dead centre at the start of intake.
//
// The numbers are a plausible small four-cylinder (86 mm bore and stroke,
// 145 mm rod, 10:1 compression). Pressures are an idealised Otto cycle: good
// enough to show shape and timing, not to predict real horsepower.

enum EngineStroke: Int, CaseIterable {
    case intake, compression, power, exhaust

    var name: String {
        switch self {
        case .intake: return "Intake"
        case .compression: return "Compression"
        case .power: return "Power"
        case .exhaust: return "Exhaust"
        }
    }

    /// Short label for narrow chart axes.
    var shortName: String {
        self == .compression ? "Compr." : name
    }

    /// What happens in this step, in plain words.
    var summary: String {
        switch self {
        case .intake: return "The piston moves down, drawing fresh air into the cylinder. Fuel is added to make a mixture that can burn."
        case .compression: return "The piston moves up, squeezing the air and fuel into a smaller space."
        case .power: return "A tiny spark lights the mixture. The expanding gases push the piston down, creating power."
        case .exhaust: return "The piston moves back up, pushing the leftover gases out of the cylinder."
        }
    }

    init(angle: Double) {
        let a = EngineKinematics.wrap720(angle)
        self = EngineStroke(rawValue: min(3, Int(a / 180))) ?? .intake
    }
}

enum EngineKinematics {
    // Geometry, in millimetres.
    static let bore: Double = 86
    static let stroke: Double = 86
    static let rodLength: Double = 145
    static var crankRadius: Double { stroke / 2 }
    static let compressionRatio: Double = 10
    static let gamma: Double = 1.35
    /// Pressure multiplier from burning the fuel at top dead centre.
    static let combustionGain: Double = 3

    // Valve timing (crank degrees in the 0–720 cycle). Intake opens a little
    // before TDC and exhaust closes a little after it: that's valve overlap.
    static let intakeOpen: Double = -24     // = 696°
    static let intakeClose: Double = 220
    static let exhaustOpen: Double = 500
    static let exhaustClose: Double = 744   // = 24°
    static let maxValveLift: Double = 10    // mm

    /// Firing order of an inline four, and each cylinder's phase lag behind cylinder 1.
    static let firingOrder = [1, 3, 4, 2]
    static func phaseOffset(cylinder: Int) -> Double {
        let slot = firingOrder.firstIndex(of: cylinder) ?? 0
        return Double(slot) * 180
    }

    static func wrap720(_ a: Double) -> Double {
        let r = a.truncatingRemainder(dividingBy: 720)
        return r < 0 ? r + 720 : r
    }

    static func wrap360(_ a: Double) -> Double {
        let r = a.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }

    // MARK: Piston motion

    /// Distance from the crank centre to the piston pin (slider-crank formula).
    static func pinHeight(angle: Double) -> Double {
        let t = angle * .pi / 180
        let r = crankRadius, l = rodLength
        return r * cos(t) + (l * l - r * r * sin(t) * sin(t)).squareRoot()
    }

    static var pinHeightTDC: Double { rodLength + crankRadius }
    static var pinHeightBDC: Double { rodLength - crankRadius }

    /// 0 at top dead centre, 1 at bottom dead centre.
    static func pistonTravel(angle: Double) -> Double {
        (pinHeightTDC - pinHeight(angle: angle)) / stroke
    }

    /// Crank-pin position relative to the crank centre (y up), in mm.
    static func crankPin(angle: Double) -> (x: Double, y: Double) {
        let t = angle * .pi / 180
        return (crankRadius * sin(t), crankRadius * cos(t))
    }

    // MARK: Valves

    /// Lift of one valve in mm, as a smooth cam bump between open and close.
    private static func lift(angle: Double, open: Double, close: Double) -> Double {
        let base = wrap720(angle)
        for a in [base - 720, base, base + 720] where a >= open && a <= close {
            let s = sin((a - open) / (close - open) * .pi)
            return maxValveLift * s * s
        }
        return 0
    }

    static func intakeLift(angle: Double) -> Double {
        lift(angle: angle, open: intakeOpen, close: intakeClose)
    }

    static func exhaustLift(angle: Double) -> Double {
        lift(angle: angle, open: exhaustOpen, close: exhaustClose)
    }

    // MARK: Volume and pressure

    /// Cylinder volume as a fraction of the swept volume, from 1/(CR-1) at TDC.
    static func volume(angle: Double) -> Double {
        clearanceVolume + pistonTravel(angle: angle)
    }

    static var clearanceVolume: Double { 1 / (compressionRatio - 1) }
    static var maxVolume: Double { clearanceVolume + 1 }

    /// Idealised cylinder pressure in atmospheres.
    static func pressure(angle: Double) -> Double {
        let a = wrap720(angle)
        let v = volume(angle: a)
        let compressed = pow(maxVolume / v, gamma)
        let peak = pow(compressionRatio, gamma) * combustionGain
        let expanded = peak * pow(clearanceVolume / v, gamma)
        let exhaustBack = 1.08

        switch a {
        case ..<180:
            return 0.92                                   // slight suction while filling
        case ..<360:
            return compressed * 0.92
        case ..<372:
            // Spark at TDC: pressure climbs over a few degrees as the flame spreads.
            let t = smoothstep((a - 360) / 12)
            return compressed * 0.92 * (1 - t) + expanded * t
        case ..<exhaustOpen:
            return expanded
        case ..<(exhaustOpen + 50):
            // Exhaust valve cracks open: blowdown to near atmospheric.
            let t = smoothstep((a - exhaustOpen) / 50)
            return expanded * (1 - t) + exhaustBack * t
        default:
            return exhaustBack
        }
    }

    /// Crank torque from one cylinder (arbitrary units): gas force × lever arm.
    static func torque(angle: Double) -> Double {
        let h = 0.5
        let dx = (pinHeight(angle: angle + h) - pinHeight(angle: angle - h)) / (2 * h)
        return (pressure(angle: angle) - 1) * -dx
    }

    /// Sum of all four cylinders' torque at a given crank angle.
    static func totalTorque(angle: Double) -> Double {
        (1...4).reduce(0) { $0 + torque(angle: angle - phaseOffset(cylinder: $1)) }
    }

    private static func smoothstep(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }
}
