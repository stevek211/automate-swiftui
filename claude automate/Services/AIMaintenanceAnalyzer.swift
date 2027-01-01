import Foundation

/// Turns a car's schedule into the shape the app uses. `ServiceStatus` works out what's due from it.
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
        var typicalMileageNote: String? = nil
        var rangeMiles: [Int]? = nil
        var fromGuide: Bool? = nil
        var when: String? = nil

        var repeatMiles: Int? { interval_miles ?? subsequent_interval_miles }
    }

    private struct OEMScheduleResponse {
        let sources: [OEMSource]
        let maintenance_items: [OEMMaintenanceItem]
    }

    // MARK: - Public API

    /// The schedule in the flat-list-with-recurrence shape that the Service Plan
    /// timeline and the statuses are worked out from, and where it came from.
    struct AnalyzerResult {
        let schedule: [OEMScheduleItemInput]
        let sources: [OEMScheduleSource]
    }

    /// Toyota's guide from our table, for any Toyota it covers.
    static func analyzeToyota(vehicle: Vehicle) async -> AnalyzerResult? {
        guard let guide = await ToyotaScheduleService.schedule(for: vehicle) else { return nil }
        return result(from: scheduleResponse(from: guide), vehicle: vehicle)
    }

    /// A schedule found by our lookup service (CarScheduleService).
    static func analyze(found: CarScheduleService.Found, vehicle: Vehicle) -> AnalyzerResult {
        let items = CarScheduleService.items(from: found, vehicle: vehicle).map { item in
            OEMMaintenanceItem(
                name: item.name, action: item.action, type: item.type,
                interval_miles: item.type == "recurring" ? item.everyMiles : nil, interval_months: item.everyMonths,
                first_due_miles: item.firstMiles, first_due_months: item.firstMonths,
                subsequent_interval_miles: item.type == "recurring_after_first" ? item.everyMiles : nil,
                subsequent_interval_months: nil,
                severe_only: nil, severe_condition: nil, category: item.category, notes: nil,
                guide_note: item.note, conditional: item.conditional, timing: item.timing,
                typicalMileageNote: item.typicalMileageNote, rangeMiles: item.rangeMiles,
                fromGuide: item.fromGuide, when: item.when
            )
        }
        let schedule = OEMScheduleResponse(sources: [], maintenance_items: items)
        return AnalyzerResult(
            schedule: result(from: schedule, vehicle: vehicle).schedule,
            sources: CarScheduleService.sources(from: found, vehicle: vehicle)
        )
    }

    private static func result(from oemSchedule: OEMScheduleResponse, vehicle: Vehicle) -> AnalyzerResult {
        let schedule = oemSchedule.maintenance_items.map { oemItemToScheduleInput($0, vehicle: vehicle) }
        let sources = oemSchedule.sources.map {
            OEMScheduleSource(type: $0.type, name: $0.name, url: $0.url)
        }
        return AnalyzerResult(schedule: schedule, sources: sources)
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
                firstDueMonths: firstMonths ?? (item.type == "one_time" ? everyMonths : nil),
                timing: item.timing,
                rangeMiles: item.rangeMiles,
                fromGuide: item.fromGuide,
                when: item.when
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
            timing: item.timing,
            typicalMileageNote: item.typicalMileageNote,
            rangeMiles: item.rangeMiles,
            fromGuide: item.fromGuide,
            when: item.when
        )
    }
}
