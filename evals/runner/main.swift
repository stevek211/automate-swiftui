import Foundation

// Runs the app's real schedule lookup (AIMaintenanceAnalyzer.analyze) for one car, several
// times, and writes each result as JSON. Started by evals/schedule_eval.py, one process per
// car, with CFFIXED_USER_HOME pointing at a private folder so the analyzer's on-disk cache
// (Documents/oem_schedules) never touches the real home folder.
//
// usage: schedule-eval '<car json>' <runs> <output dir for this car>

struct Car: Codable {
    let year: Int
    let make: String
    let model: String
    var trim: String?
    var mileage: Int?
    var vin: String?
    var annualMileage: String?
}

struct ItemOut: Codable {
    let name: String
    let action: String
    let category: String
    let type: String
    let intervalMiles: Int?
    let firstDueMiles: Int?
    let subsequentIntervalMiles: Int?
    let severeOnly: Bool
    /// What the app actually places on the timeline (after the typical-interval fallback).
    let resolvedIntervalMiles: Int?
    let resolvedFirstDueMiles: Int?
    /// True when the lookup gave no interval and the app filled in a typical one.
    let usesTypicalInterval: Bool
}

struct MilestoneOut: Codable {
    let mileage: Int
    let items: [String]
}

struct RunOut: Codable {
    let car: Car
    let run: Int
    let durationSeconds: Double
    let error: String?
    let items: [ItemOut]
    let sources: [OEMScheduleSource]
    let milestones: [MilestoneOut]
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

let args = CommandLine.arguments
guard args.count == 4, let runs = Int(args[2]), runs > 0,
      let car = try? JSONDecoder().decode(Car.self, from: Data(args[1].utf8)) else {
    fail("usage: schedule-eval '<car json>' <runs> <output dir>")
}
let outDir = URL(fileURLWithPath: args[3]).standardizedFileURL
let fm = FileManager.default

// The analyzer caches under Documents/oem_schedules. Refuse to run unless that resolves
// inside our output folder, so we never read or delete the user's real files.
let cacheDir = fm.urls(for: .documentDirectory, in: .userDomainMask).first!
    .appendingPathComponent("oem_schedules").standardizedFileURL
guard cacheDir.path.hasPrefix(outDir.path + "/") else {
    fail("Cache folder \(cacheDir.path) is outside \(outDir.path) — set CFFIXED_USER_HOME.")
}

let vehicle = Vehicle(
    id: UUID(), year: car.year, make: car.make, model: car.model, trim: car.trim,
    mileage: car.mileage ?? 30_000, color: "", vin: car.vin, healthScore: 0,
    lastService: nil, nextService: nil, maintenanceCurrent: 0, maintenanceTotal: 0,
    usage: [], conditions: [], annualMileage: car.annualMileage
)

let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

for run in 1...runs {
    // Empty the cache so every run is a fresh lookup.
    try? fm.removeItem(at: cacheDir)

    let start = Date()
    var output: RunOut
    do {
        let result = try await AIMaintenanceAnalyzer.analyze(
            vehicle: vehicle, answers: [:], oilMileage: "", brakeMileage: ""
        )
        let plan = ServicePlanBuilder.build(items: result.schedule, currentMileage: vehicle.mileage)
        output = RunOut(
            car: car, run: run, durationSeconds: Date().timeIntervalSince(start), error: nil,
            items: result.schedule.map {
                ItemOut(
                    name: $0.name, action: $0.action.rawValue, category: $0.category,
                    type: $0.type.rawValue, intervalMiles: $0.intervalMiles,
                    firstDueMiles: $0.firstDueMiles,
                    subsequentIntervalMiles: $0.subsequentIntervalMiles, severeOnly: $0.severeOnly,
                    resolvedIntervalMiles: $0.resolvedIntervalMiles,
                    resolvedFirstDueMiles: $0.resolvedFirstDueMiles,
                    usesTypicalInterval: $0.usesTypicalInterval
                )
            },
            sources: result.sources,
            milestones: plan.milestones.map { m in
                MilestoneOut(mileage: m.mileage, items: m.items.map { "\($0.action.rawValue) \($0.name)" })
            }
        )
    } catch {
        output = RunOut(
            car: car, run: run, durationSeconds: Date().timeIntervalSince(start),
            error: String(describing: error), items: [], sources: [], milestones: []
        )
    }

    try encoder.encode(output).write(to: outDir.appendingPathComponent("run-\(run).json"))

    // Keep the raw Perplexity schedule (what the app would have cached) next to it.
    if let cached = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil),
       let raw = cached.first(where: { $0.pathExtension == "json" }) {
        let dest = outDir.appendingPathComponent("run-\(run).raw.json")
        try? fm.removeItem(at: dest)
        try? fm.moveItem(at: raw, to: dest)
    }
    print("EVAL run \(run)/\(runs) done: \(output.error ?? "\(output.items.count) items")")
}
