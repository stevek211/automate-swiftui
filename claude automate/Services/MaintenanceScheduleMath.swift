import Foundation

// Some manufacturers (Honda/Acura "Maintenance Minder", GM "Oil Life Monitor", BMW CBS…)
// don't publish fixed mileages for most services — the dashboard decides. The AI schedule
// then comes back with recurring items that have NO interval. Without a number those items
// can't be placed on the timeline or given a status, so we fall back to typical intervals.

enum TypicalServiceIntervals {
    /// A typical interval in miles for a recurring service the OEM gave no fixed mileage for.
    static func miles(name: String, category: String, action: ServiceAction) -> Int {
        let n = name.lowercased()

        // Name-specific first.
        if n.contains("timing belt") { return 100_000 }
        if n.contains("spark plug") { return 100_000 }
        if n.contains("coolant") { return 60_000 }
        if n.contains("brake fluid") { return 30_000 }
        if n.contains("transmission") || n.contains("transfer") || n.contains("differential") { return 30_000 }
        if n.contains("air cleaner") || n.contains("air filter") || n.contains("cabin")
            || n.contains("pollen") { return 30_000 }
        if n.contains("drive belt") || n.contains("serpentine") { return 30_000 }
        if n.contains("repair kit") { return 15_000 }
        if n.contains("oil") && !n.contains("fluid") { return 7_500 }
        if action == .rotate || (n.contains("tire") && n.contains("rotat")) { return 7_500 }

        switch category {
        case "oil": return 7_500
        case "tires": return action.isInspection ? 15_000 : 7_500
        case "filters": return 30_000
        case "transmission": return 30_000
        case "cooling": return 60_000
        case "ignition": return 100_000
        case "belts": return 30_000
        case "fluids": return action == .replace ? 30_000 : 15_000
        default: return 15_000 // general inspections (brakes, suspension, exhaust, lines…)
        }
    }
}

extension OEMScheduleItemInput {
    /// Dates the guide items that a car's saved schedule didn't have, so visits logged before then
    /// aren't counted as missing them (see `ServiceStatus.asLogged`).
    static func marking(_ new: [Self], addedSince old: [Self], on date: Date) -> [Self] {
        func key(_ item: Self) -> String { "\(item.name.lowercased())|\(item.action.isInspection)" }
        let before = Dictionary(old.map { (key($0), $0) }, uniquingKeysWith: { first, _ in first })
        return new.map { item in
            var item = item
            // One that had no mileage before wasn't part of any visit either.
            if let same = before[key(item)], same.resolvedFirstDueMiles != nil || item.resolvedFirstDueMiles == nil {
                item.addedOn = same.addedOn
            } else {
                item.addedOn = date
            }
            return item
        }
    }

    /// True when the guide gives a time and no mileage at all.
    var isTimeOnly: Bool {
        guard (intervalMonths ?? firstDueMonths ?? 0) > 0 else { return false }
        return [intervalMiles, firstDueMiles, subsequentIntervalMiles].allSatisfy { ($0 ?? 0) <= 0 }
    }

    /// The note on an oil change we show at a typical mileage (see `CarScheduleService.typicalOilChange`).
    static let unconfirmedMileageNote = "Typical mileage. We couldn't confirm the exact one for your car, so check your owner's manual"

    /// "Typical interval: 5,000–10,000 miles", when the mileage is what dealers usually say.
    /// An oil change nobody gave a mileage for says so instead.
    var typicalIntervalText: String? {
        if note == Self.unconfirmedMileageNote { return "Typical mileage, not confirmed for your car" }
        guard typicalMileageNote != nil, let rangeMiles, rangeMiles.count == 2 else { return nil }
        let span = "\(rangeMiles[0].formatted())–\(rangeMiles[1].formatted()) miles"
        // A one-time service's range is for the changes after the first.
        return (type == .oneTime ? "Typical interval after this: " : "Typical interval: ") + span
    }

    /// The guide's wording for a time-only service: "Every 3 years",
    /// "At 3 years, then every 2 years". nil for services with a mileage.
    var timeIntervalText: String? {
        guard isTimeOnly else { return nil }
        // The dashboard decides, but the guide sets a longest time.
        if timing == .dashboard, let most = intervalMonths, most > 0 { return "At least every \(most == 12 ? "year" : most == 1 ? "month" : Self.duration(most))" }
        guard let every = intervalMonths, every > 0 else {
            return firstDueMonths.map { "Once, at \(Self.duration($0))" }
        }
        let repeats = "every \(every == 12 ? "year" : every == 1 ? "month" : Self.duration(every))"
        if let first = firstDueMonths, first > 0, first != every {
            return "At \(Self.duration(first)), then \(repeats)"
        }
        return repeats.prefix(1).uppercased() + repeats.dropFirst()
    }

    /// 36 → "3 years", 18 → "18 months".
    private static func duration(_ months: Int) -> String {
        guard months % 12 == 0 else { return months == 1 ? "1 month" : "\(months) months" }
        return months == 12 ? "1 year" : "\(months / 12) years"
    }

    var isMileageEstimate: Bool {
        usesTypicalInterval || typicalMileageNote != nil || note == Self.unconfirmedMileageNote
            || note?.hasPrefix("Typical mileage") == true
    }

    /// True when the OEM gave no repeat mileage and we fall back to a typical one.
    var usesTypicalInterval: Bool {
        guard type != .oneTime, !isTimeOnly, timing == nil else { return false }
        return (intervalMiles ?? 0) <= 0 && (subsequentIntervalMiles ?? 0) <= 0
    }

    /// The repeat interval in miles: the OEM's if present, otherwise a typical one.
    /// nil for one-time items and services the guide schedules only by time.
    var resolvedIntervalMiles: Int? {
        if isTimeOnly || timing != nil { return nil }
        switch type {
        case .oneTime:
            return nil
        case .recurring:
            if let interval = intervalMiles ?? subsequentIntervalMiles, interval > 0 { return interval }
        case .recurringAfterFirst:
            if let interval = subsequentIntervalMiles ?? intervalMiles, interval > 0 { return interval }
        }
        return TypicalServiceIntervals.miles(name: name, category: category, action: action)
    }

    /// Mileage of the first scheduled occurrence.
    var resolvedFirstDueMiles: Int? {
        if let first = firstDueMiles, first > 0 { return first }
        if type == .oneTime { return intervalMiles }
        return resolvedIntervalMiles
    }

    /// The scheduled occurrences either side of `mileage`:
    /// `previous` is the latest one at or below it, `next` the first one above it.
    func occurrences(around mileage: Int) -> (previous: Int?, next: Int?) {
        guard let first = resolvedFirstDueMiles else { return (nil, nil) }
        if mileage < first { return (nil, first) }
        guard let interval = resolvedIntervalMiles, interval > 0 else { return (first, nil) }
        let steps = (mileage - first) / interval
        let previous = first + steps * interval
        return (previous, previous + interval)
    }
}

enum MaintenanceScheduleMath {
    struct Result {
        let status: MaintenanceStatus
        let dueMileage: Int?
        let description: String
    }

    /// Status for an item when we have no record of when it was last done.
    ///
    /// - `historyUnknown`: the user was asked about this kind of service and said
    ///   they don't know / it hasn't been done. Then a scheduled occurrence that has
    ///   already passed counts as needing attention.
    /// - Otherwise we assume past occurrences were done and look at the next one.
    static func scheduleStatus(
        for item: OEMScheduleItemInput,
        currentMileage: Int,
        historyUnknown: Bool
    ) -> Result {
        if let time = item.timeIntervalText {
            return Result(
                status: .onTrack,
                dueMileage: nil,
                description: "Your car's guide goes by time for this, not miles: \(time.prefix(1).lowercased() + time.dropFirst())."
            )
        }

        let (previous, next) = item.occurrences(around: currentMileage)
        let typicalNote = item.usesTypicalInterval
            ? " Your car has no fixed mileage for this, so this is a typical interval — follow your dashboard reminder if it comes up sooner."
            : ""

        if historyUnknown, let previous {
            return Result(
                status: .overdue,
                dueMileage: nil,
                description: "No record of this being done. It was scheduled at around \(previous.formatted()) miles — worth getting it checked." + typicalNote
            )
        }

        if let next {
            let remaining = next - currentMileage
            let interval = item.resolvedIntervalMiles ?? next
            let threshold = max(500, Int(Double(interval) * 0.15))
            let status: MaintenanceStatus = remaining <= threshold ? .dueSoon : .onTrack
            return Result(
                status: status,
                dueMileage: next,
                description: "Next due at around \(next.formatted()) miles (\(remaining.formatted()) miles to go)." + typicalNote
            )
        }

        if let previous {
            return Result(
                status: .onTrack,
                dueMileage: nil,
                description: "Scheduled once, at around \(previous.formatted()) miles. Nothing further is scheduled."
            )
        }

        return Result(
            status: .onTrack,
            dueMileage: nil,
            description: "No fixed schedule for this. Follow your car's dashboard maintenance reminder."
        )
    }
}
