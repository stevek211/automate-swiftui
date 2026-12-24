import Foundation

/// Turns a car's schedule into what this owner has due, from their mileage and service history.
/// The schedule comes from Toyota's guides in our own table (ToyotaScheduleService) or from our
/// lookup service (CarScheduleService). The app never searches for one itself.
enum AIMaintenanceAnalyzer {

    // MARK: - OEM Schedule Response Models

    private struct OEMSource {
        let type: String
        let name: String
        let url: String?
    }

    private struct OEMMaintenanceItem {
        let name: String
        let action: String
        let type: String // "recurring" | "one_time" | "recurring_after_first"
        let interval_miles: Int?
        let interval_months: Int?
        let first_due_miles: Int?
        let first_due_months: Int?
        let subsequent_interval_miles: Int?
        let subsequent_interval_months: Int?
        let severe_only: Bool?
        let severe_condition: String?
        let category: String
        let notes: String?
        var guide_note: String? = nil
        var conditional: Bool? = nil
        var timing: OEMScheduleItemInput.Timing? = nil

        var repeatMiles: Int? { interval_miles ?? subsequent_interval_miles }
    }

    private struct OEMScheduleResponse {
        let sources: [OEMSource]
        let maintenance_items: [OEMMaintenanceItem]
    }

    // MARK: - Public API

    /// Bundled analyzer result: personalized maintenance items (status/due
    /// math) + the raw OEM schedule in the flat-list-with-recurrence shape
    /// that the Service Plan timeline renders from.
    struct AnalyzerResult {
        let items: [MaintenanceItem]
        let schedule: [OEMScheduleItemInput]
        let sources: [OEMScheduleSource]
    }

    /// Toyota's guide from our table, for any Toyota it covers.
    static func analyzeToyota(vehicle: Vehicle, answers: [String: String], oilMileage: String) async -> AnalyzerResult? {
        guard let guide = await ToyotaScheduleService.schedule(for: vehicle) else { return nil }
        return result(from: scheduleResponse(from: guide), vehicle: vehicle, answers: answers, oilMileage: oilMileage, brakeMileage: "")
    }

    /// A schedule found by our lookup service (CarScheduleService).
    static func analyze(
        found: CarScheduleService.Found, vehicle: Vehicle, answers: [String: String], oilMileage: String
    ) -> AnalyzerResult {
        let items = CarScheduleService.items(from: found, vehicle: vehicle).map { item in
            OEMMaintenanceItem(
                name: item.name, action: item.action, type: item.type,
                interval_miles: item.type == "recurring" ? item.everyMiles : nil, interval_months: item.everyMonths,
                first_due_miles: item.firstMiles, first_due_months: item.firstMonths,
                subsequent_interval_miles: item.type == "recurring_after_first" ? item.everyMiles : nil,
                subsequent_interval_months: nil,
                severe_only: nil, severe_condition: nil, category: item.category, notes: nil,
                guide_note: item.note, timing: item.timing
            )
        }
        let schedule = OEMScheduleResponse(sources: [], maintenance_items: items)
        let plan = result(from: schedule, vehicle: vehicle, answers: answers, oilMileage: oilMileage, brakeMileage: "")
        return AnalyzerResult(
            items: plan.items.map { item in
                guard found.source != "none", let label = found.label else { return item }
                var item = item
                item.description += " (\(label).)"
                return item
            },
            schedule: plan.schedule,
            sources: CarScheduleService.sources(from: found, vehicle: vehicle)
        )
    }

    private static func result(
        from oemSchedule: OEMScheduleResponse, vehicle: Vehicle, answers: [String: String],
        oilMileage: String, brakeMileage: String
    ) -> AnalyzerResult {
        // Phase 2: Deterministic local personalization (no API call)
        print("🔧 [AIAnalyzer] Phase 2: Personalizing locally with deterministic math...")
        let items = personalizeLocally(
            oemSchedule: oemSchedule,
            vehicle: vehicle,
            answers: answers,
            oilMileage: oilMileage,
            brakeMileage: brakeMileage
        )

        print("🔧 [AIAnalyzer] ✅ Mapped \(items.count) personalized maintenance items")
        for item in items {
            print("  [\(item.status.rawValue)] \(item.name) — due: \(item.dueMileage.map { "\($0) mi" } ?? "n/a")")
        }

        let schedule = oemSchedule.maintenance_items.map { oemItemToScheduleInput($0, vehicle: vehicle) }
        let sources = oemSchedule.sources.map {
            OEMScheduleSource(type: $0.type, name: $0.name, url: $0.url)
        }
        return AnalyzerResult(items: items, schedule: schedule, sources: sources)
    }

    private static func scheduleResponse(from guide: ToyotaScheduleService.Guide) -> OEMScheduleResponse {
        OEMScheduleResponse(
            sources: [OEMSource(type: "official", name: guide.sourceName, url: guide.sourceURL)],
            maintenance_items: guide.items.map {
                OEMMaintenanceItem(
                    name: $0.name, action: $0.action, type: $0.type,
                    interval_miles: $0.interval_miles, interval_months: $0.interval_months,
                    first_due_miles: $0.first_due_miles, first_due_months: $0.first_due_months,
                    subsequent_interval_miles: $0.subsequent_interval_miles,
                    subsequent_interval_months: $0.subsequent_interval_months,
                    severe_only: $0.severe_only, severe_condition: $0.severe_condition,
                    category: $0.category, notes: nil,
                    guide_note: $0.notes, conditional: $0.isConditional
                )
            }
        )
    }

    // MARK: - Phase 2: Deterministic Local Personalization

    private static func personalizeLocally(
        oemSchedule: OEMScheduleResponse,
        vehicle: Vehicle,
        answers: [String: String],
        oilMileage: String,
        brakeMileage: String
    ) -> [MaintenanceItem] {
        let currentMileage = vehicle.mileage

        // Parse mileage inputs
        let lastOilMileage = Int(oilMileage.replacingOccurrences(of: ",", with: ""))
        let lastBrakeMileage = Int(brakeMileage.replacingOccurrences(of: ",", with: ""))

        // Map category → (answer key, last service mileage if available)
        let categoryToHistory: [String: (answerKey: String, lastMileage: Int?)] = [
            "oil": ("oilRecency", lastOilMileage),
            "tires": ("tire", nil),
            "brakes": ("brake", lastBrakeMileage),
            "filters": ("air", nil),
            "battery": ("battery", nil),
            "transmission": ("transmission", nil),
        ]

        // Use severe intervals if applicable
        let severeConditions = ["Snow", "Dust", "Delivery/Rideshare", "City driving"]
        let hasSevere = vehicle.conditions.contains(where: { severeConditions.contains($0) }) ||
                        vehicle.usage.contains("Delivery/Rideshare")

        var items: [MaintenanceItem] = []

        for oemItem in oemSchedule.maintenance_items {
            // Skip items that only apply under severe conditions if user isn't severe.
            if (oemItem.severe_only ?? false) && !hasSevere {
                continue
            }

            // Not a service of its own here: its rule is added to the normal item below.
            if oemItem.conditional ?? false { continue }

            // Nothing to say about when it's due; the Service Plan lists it as unknown.
            if oemItem.timing == .unknown { continue }

            // In severe conditions the shorter severe interval replaces the normal one, so the
            // owner doesn't see the same service twice with two different due mileages.
            if hasSevere, !(oemItem.severe_only ?? false), let normal = oemItem.repeatMiles,
               oemSchedule.maintenance_items.contains(where: {
                   ($0.severe_only ?? false) && $0.name == oemItem.name && $0.action == oemItem.action
                       && ($0.repeatMiles ?? .max) < normal
               }) {
                continue
            }

            // Schedule shape with gaps filled: a missing first or repeat mileage worked out from
            // its months, and a typical interval when the OEM gives none (Maintenance Minder cars).
            let scheduleItem = oemItemToScheduleInput(oemItem, vehicle: vehicle)
            let interval = scheduleItem.resolvedIntervalMiles ?? 0

            let history = categoryToHistory[oemItem.category]
            let answer = history.flatMap { answers[$0.answerKey] }
            let lastMileage = history?.lastMileage

            if interval > 0, let lastMileage {
                // We have exact mileage — do precise math
                let nextDue = lastMileage + interval
                let remaining = nextDue - currentMileage
                let threshold = Int(Double(interval) * 0.15)

                let status: MaintenanceStatus
                let description: String

                if currentMileage > nextDue {
                    let overdueBy = currentMileage - nextDue
                    status = .overdue
                    description = "Last serviced at \(lastMileage.formatted()) miles. Was due at ~\(nextDue.formatted()) miles — overdue by ~\(overdueBy.formatted()) miles."
                } else if remaining <= threshold {
                    status = .dueSoon
                    description = "Last serviced at \(lastMileage.formatted()) miles. Due at ~\(nextDue.formatted()) miles — only \(remaining.formatted()) miles remaining."
                } else {
                    status = .onTrack
                    description = "Last serviced at \(lastMileage.formatted()) miles. Next due at ~\(nextDue.formatted()) miles (\(remaining.formatted()) miles remaining)."
                }

                items.append(makeItem(
                    oemItem: oemItem, vehicle: vehicle, status: status, dueMileage: nextDue,
                    description: description + guideAdvice(for: oemItem, in: oemSchedule)
                ))
            } else if interval > 0 || scheduleItem.isTimeOnly, let answer, answer != "unknown" {
                // Time-based answer only — estimate status from the bucket
                let (status, description) = statusFromTimeBucket(
                    answer: answer, category: oemItem.category, itemName: oemItem.name,
                    intervalMiles: interval, intervalMonths: scheduleItem.intervalMonths ?? oemItem.interval_months,
                    annualMiles: MileageReminder.annualMiles(for: vehicle)
                )
                // Estimate next due mileage from current position
                let estimatedDue = scheduleItem.isTimeOnly ? nil : status == .onTrack ? currentMileage + interval : currentMileage
                items.append(makeItem(
                    oemItem: oemItem, vehicle: vehicle, status: status, dueMileage: estimatedDue,
                    description: description + guideAdvice(for: oemItem, in: oemSchedule)
                ))
            } else {
                // No usable history: place the item on its schedule. It only counts as
                // overdue if we asked about this kind of service, the user didn't know,
                // and a scheduled occurrence has already passed. A one-time item that
                // isn't due yet (spark plugs at 105k on a 56k car) is on track.
                let result = MaintenanceScheduleMath.scheduleStatus(
                    for: scheduleItem,
                    currentMileage: currentMileage,
                    historyUnknown: history != nil
                )
                items.append(makeItem(
                    oemItem: oemItem, vehicle: vehicle, status: result.status,
                    dueMileage: result.dueMileage,
                    description: result.description + guideAdvice(for: oemItem, in: oemSchedule)
                ))
            }
        }

        return items
    }

    /// The guide's tip for a service, plus any "only if" rule that can bring it forward.
    private static func guideAdvice(for item: OEMMaintenanceItem, in schedule: OEMScheduleResponse) -> String {
        let rule = schedule.maintenance_items.first {
            ($0.conditional ?? false) && $0.name == item.name && $0.action == item.action
        }
        let early = (item.severe_only ?? false) ? nil : rule?.guide_note.map {
            "\($0), have it changed at your next 5,000-mile visit instead."
                .replacingOccurrences(of: "Only if", with: "If")
        }
        return [item.guide_note, early].compactMap { $0 }.map { " " + $0 }.joined()
    }

    /// Maps a time-bucket answer to a status and description string.
    private static func statusFromTimeBucket(
        answer: String, category: String, itemName: String,
        intervalMiles: Int, intervalMonths: Int?, annualMiles: Int
    ) -> (MaintenanceStatus, String) {
        // Estimate how "stale" the service is based on the answer bucket
        let monthsSinceService: Int
        switch answer {
        // Oil buckets
        case "within-3m": monthsSinceService = 2
        case "3-6m": monthsSinceService = 5
        case "6-12m": monthsSinceService = 9
        case "over-1y": monthsSinceService = 15
        // Tire buckets
        case "within-6m", "with-oil": monthsSinceService = 3
        // Brake buckets
        case "within-1y": monthsSinceService = 6
        case "1-2y": monthsSinceService = 18
        case "2-3y", "over-2y": monthsSinceService = 30
        case "over-3y": monthsSinceService = 42
        // Air filter buckets
        case "within-2y": monthsSinceService = 12
        case "at-service": monthsSinceService = 6
        // Battery buckets
        case "recent": monthsSinceService = 6
        case "not-recent": monthsSinceService = 36
        case "no": monthsSinceService = 60
        case "2023-2024": monthsSinceService = 24
        case "before-2023": monthsSinceService = 36
        case "original": monthsSinceService = 60
        default: monthsSinceService = 24
        }

        // No time in the guide: work out how long this owner takes to drive the interval.
        let intervalMo = intervalMonths ?? (intervalMiles > 0 ? max(1, intervalMiles * 12 / max(1, annualMiles)) : 12)
        let bucketLabel = answer.replacingOccurrences(of: "-", with: " ")
        // Services the guide schedules only by time have no mileage to show.
        let interval = intervalMiles <= 0 ? "\(intervalMo)-month"
            : intervalMonths == nil ? "\(intervalMiles.formatted())-mile"
            : "\(intervalMiles.formatted())-mile / \(intervalMo)-month"

        if monthsSinceService > intervalMo + 3 {
            return (.overdue,
                    "Last serviced approximately \(bucketLabel) ago. \(interval) interval — likely overdue. Recommend service soon.")
        } else if monthsSinceService >= intervalMo - 2 {
            return (.dueSoon,
                    "Last serviced approximately \(bucketLabel) ago. \(interval) interval — coming due soon.")
        } else {
            return (.onTrack,
                    "Last serviced approximately \(bucketLabel) ago. \(interval) interval — on track.")
        }
    }

    /// Helper to construct a MaintenanceItem from an OEM item.
    private static func makeItem(
        oemItem: OEMMaintenanceItem, vehicle: Vehicle,
        status: MaintenanceStatus, dueMileage: Int?, description: String
    ) -> MaintenanceItem {
        // Our schedules carry no cost or DIY estimates.
        // The Service Maintenance Timeline task will decide whether to remove these
        // fields from MaintenanceItem or backfill them from another source.
        MaintenanceItem(
            id: UUID(),
            vehicleId: vehicle.id,
            name: oemItem.name,
            status: status,
            dueDate: nil,
            dueMileage: dueMileage,
            description: description,
            estimatedCostLow: 0,
            estimatedCostHigh: 0,
            category: "ai-\(oemItem.category)",
            diyDifficulty: 3
        )
    }

    // MARK: - OEM → ServicePlan bridge

    private static func oemItemToScheduleInput(_ item: OEMMaintenanceItem, vehicle: Vehicle) -> OEMScheduleItemInput {
        func positive(_ value: Int?) -> Int? { (value ?? 0) > 0 ? value : nil }

        // The guide gives only a time ("every 3 years"): keep it as a time, not a made-up mileage.
        let hasMiles = [item.interval_miles, item.first_due_miles, item.subsequent_interval_miles]
            .contains { positive($0) != nil }
        let everyMonths = item.type == "recurring_after_first"
            ? positive(item.subsequent_interval_months) ?? positive(item.interval_months)
            : positive(item.interval_months) ?? positive(item.subsequent_interval_months)
        let firstMonths = positive(item.first_due_months)
        if !hasMiles, everyMonths != nil || firstMonths != nil {
            return OEMScheduleItemInput.make(
                name: item.name,
                action: item.action,
                category: item.category,
                type: item.type,
                intervalMiles: nil,
                firstDueMiles: nil,
                subsequentIntervalMiles: nil,
                severeOnly: item.severe_only ?? false,
                note: item.guide_note,
                conditional: item.conditional,
                intervalMonths: item.type == "one_time" ? nil : everyMonths,
                firstDueMonths: firstMonths ?? (item.type == "one_time" ? everyMonths : nil)
            )
        }

        // A mileage for one part of the schedule and only a time for the other: fill the gap
        // using the owner's yearly mileage.
        let milesPerMonth = Double(MileageReminder.annualMiles(for: vehicle)) / 12
        func miles(fromMonths months: Int?) -> Int? {
            guard let months, months > 0 else { return nil }
            return max(5_000, Int((Double(months) * milesPerMonth / 5_000).rounded()) * 5_000)
        }

        return OEMScheduleItemInput.make(
            name: item.name,
            action: item.action,
            category: item.category,
            type: item.type,
            intervalMiles: positive(item.interval_miles) ?? miles(fromMonths: item.interval_months),
            firstDueMiles: positive(item.first_due_miles) ?? miles(fromMonths: item.first_due_months),
            subsequentIntervalMiles: positive(item.subsequent_interval_miles)
                ?? miles(fromMonths: item.subsequent_interval_months),
            severeOnly: item.severe_only ?? false,
            note: item.guide_note,
            conditional: item.conditional,
            timing: item.timing
        )
    }
}
