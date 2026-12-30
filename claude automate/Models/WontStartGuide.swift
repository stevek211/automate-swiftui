import Foundation

/// The "Won't Start" guide, read from wont_start.json so it works offline.
struct WontStartGuide: Decodable {
    let intro: String
    let disclaimer: String
    let electricOrHybridNote: String
    let symptoms: [WontStartSymptom]
    let voltage: Voltage
    let jumpStart: JumpStartGuide

    struct Voltage: Decodable {
        let resting: VoltageCheck
        let running: VoltageCheck
    }

    static let shared: WontStartGuide? = {
        guard let url = Bundle.main.url(forResource: "wont_start", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let guide = try? JSONDecoder().decode(WontStartGuide.self, from: data) else {
            assertionFailure("wont_start.json is missing or unreadable")
            return nil
        }
        return guide
    }()

    func symptom(id: String) -> WontStartSymptom? { symptoms.first { $0.id == id } }

    /// The volt sliders a symptom asks for.
    func voltageChecks(for symptom: WontStartSymptom) -> [VoltageCheck] {
        switch symptom.showVoltage {
        case .resting: [voltage.resting]
        case .running: [voltage.running]
        case .both: [voltage.resting, voltage.running]
        case nil: []
        }
    }
}

struct WontStartSymptom: Decodable, Identifiable, Hashable {
    enum VoltageKind: String, Decodable { case resting, running, both }

    let id: String
    let title: String
    let likely: String
    /// Ids of the parts involved, matching battery_parts.json.
    let parts: [String]
    let why: String
    let check: [String]
    let next: [String]
    let callForHelp: String
    let urgent: Bool?
    let showJumpStart: Bool
    let showVoltage: VoltageKind?
}

/// A volt slider and what its readings mean.
struct VoltageCheck: Decodable {
    enum Tone: String, Decodable { case good, watch, bad }

    struct Band: Decodable {
        /// Readings under this fall in the band. nil for the last band, which takes the rest.
        let below: Double?
        let verdict: String
        let tone: Tone
    }

    let title: String
    let how: String
    let min: Double
    let max: Double
    let start: Double
    let step: Double
    let note: String?
    let bands: [Band]

    /// Rounds to 0.1 first, so a slider's 11.999999 counts as 12.0.
    static func rounded(_ volts: Double) -> Double { (volts * 10).rounded() / 10 }

    func band(for volts: Double) -> Band? {
        let volts = Self.rounded(volts)
        return bands.first { band in band.below.map { volts < $0 } ?? true }
    }
}

struct JumpStartGuide: Decodable {
    let title: String
    let neverIf: String
    let before: [String]
    let steps: [String]
    let after: String
    let acid: String
}

extension Vehicle {
    /// Electric cars and hybrids start differently, so the guide hides jump-starting and volts for them.
    /// The engine comes from the VIN, and catches hybrids whose name doesn't say so, like a Prius.
    var isElectricOrHybrid: Bool {
        isElectric || [model, trim, engine].contains { $0?.localizedCaseInsensitiveContains("hybrid") == true }
    }
}
