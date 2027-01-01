import Foundation

// Checks the maintenance status rules (Services/ServiceStatus.swift) with made-up cars.
// Run with evals/status-tests/run.sh.

nonisolated(unsafe) var failures = 0
func check(_ what: String, _ got: MaintenanceItem?, _ status: MaintenanceStatus?, _ due: Int? = nil) {
    let ok = got?.status == status && got?.dueMileage == due
    if !ok { failures += 1 }
    print("\(ok ? "ok  " : "FAIL") \(what)" + (ok ? "" : ": got \(got?.status.rawValue ?? "nothing") \(got?.dueMileage ?? -1)"))
}

let id = UUID()
func car(_ miles: Int) -> Vehicle {
    Vehicle(id: id, year: 2018, make: "Honda", model: "Civic", mileage: miles, color: "", healthScore: 0,
            maintenanceCurrent: 0, maintenanceTotal: 0, usage: [], conditions: [], annualMileage: "10k-15k")
}
func svc(_ name: String, _ action: String = "replace", every: Int? = nil, first: Int? = nil, type: String = "recurring",
         months: Int? = nil, timing: OEMScheduleItemInput.Timing? = nil) -> OEMScheduleItemInput {
    .make(name: name, action: action, category: "", type: type,
          intervalMiles: type == "recurring" ? every : nil, firstDueMiles: first,
          subsequentIntervalMiles: type == "recurring" ? nil : every, intervalMonths: months, timing: timing)
}
func log(_ name: String, _ miles: Int, daysAgo: Double = 0, note: String? = nil) -> ServiceLog {
    ServiceLog(id: UUID(), vehicleId: id, name: name, date: .now.addingTimeInterval(-daysAgo * 86_400), mileage: miles, cost: 0, notes: note, category: .other)
}
func answer(_ name: String, _ miles: Int, daysAgo: Double = 0, _ note: String = ServiceLog.roughAnswerNote) -> ServiceLog {
    var a = log("[Baseline] " + name, miles, daysAgo: daysAgo, note: note); a.shop = ServiceLog.baselineShop; return a
}
func item(_ s: OEMScheduleItemInput, _ miles: Int, _ logs: [ServiceLog] = []) -> MaintenanceItem? {
    ServiceStatus.items(for: car(miles), schedule: [s], logs: logs).first
}

let oil = svc("Oil & filter change", every: 5_000)
let trans = svc("Transmission fluid", every: 60_000)
let told = answer("Oil Change", 40_000, ServiceLog.exactAnswerNote)

// Maya's story
check("oil on track at 42,000", item(oil, 42_000, [told]), .onTrack, 45_000)
check("oil on track just before the window", item(oil, 44_249, [told]), .onTrack, 45_000)
check("oil due soon at 44,250", item(oil, 44_250, [told]), .dueSoon, 45_000)
check("oil due soon at exactly 45,000", item(oil, 45_000, [told]), .dueSoon, 45_000)
check("oil overdue at 46,000", item(oil, 46_000, [told]), .overdue, 45_000)
check("logging it at 46,000 clears it", item(oil, 46_000, [told, log("Oil Change", 46_000)]), .onTrack, 51_000)
check("transmission unknown, 30,000 passed", item(svc("Transmission fluid", every: 30_000), 42_000), .noRecord)
check("logging transmission clears it", item(svc("Transmission fluid", every: 30_000), 46_000, [log("Transmission Fluid", 46_000)]), .onTrack, 76_000)

// Answers
check("never done, 20,000-mile car", item(trans, 20_000, [answer("Transmission Fluid", 0, ServiceLog.neverDoneNote)]), .onTrack, 60_000)
check("never done, 70,000-mile car", item(trans, 70_000, [answer("Transmission Fluid", 0, ServiceLog.neverDoneNote)]), .overdue, 60_000)
check("a logged service beats never", item(trans, 70_000, [answer("Transmission Fluid", 0, ServiceLog.neverDoneNote), log("CVT fluid", 65_000)]), .onTrack, 125_000)
check("unknown but not reached yet", item(trans, 20_000), .onTrack, 60_000)
check("rough answer", item(oil, 46_000, [answer("Oil Change", 43_000)]), .onTrack, 48_000)
check("logged service replaces a rough answer", item(oil, 46_000, [answer("Oil Change", 43_000, daysAgo: 60), log("Oil change", 42_500, daysAgo: 70)]), .onTrack, 47_500)
check("an old receipt doesn't", item(oil, 46_000, [answer("Oil Change", 43_000, daysAgo: 60), log("Oil change", 30_000, daysAgo: 700)]), .onTrack, 48_000)
check("later answer beats the setup one", item(oil, 46_000, [answer("Oil Change", 43_000), answer("Oil & filter change", 40_000, ServiceLog.exactAnswerNote)]), .overdue, 45_000)

// Matching
let engineAir = svc("Engine air filter", every: 30_000), cabin = svc("Cabin air filter", every: 15_000)
check("engine filter log doesn't cover cabin", item(cabin, 40_000, [log("Engine Air Filter", 39_000)]), .noRecord)
check("cabin filter log doesn't cover engine", item(engineAir, 40_000, [log("Cabin Air Filter", 39_000)]), .noRecord)
check("quick pick 'Air Filter Replacement' is the engine one", item(engineAir, 40_000, [log("Air Filter Replacement", 39_000)]), .onTrack, 69_000)
check("old single air filter answer still covers cabin", item(cabin, 40_000, [answer("Air Filter", 39_000)]), .onTrack, 54_000)
check("transmission doesn't cover differential", item(svc("Differential fluid", every: 30_000), 40_000, [log("Transmission Fluid", 39_000)]), .noRecord)
check("brake pads cover brake inspection", item(svc("Brake inspection", "inspect", every: 10_000), 40_000, [log("Brake Pad Replacement", 39_000)]), .onTrack, 49_000)
check("brake pads don't cover brake fluid", item(svc("Brake fluid", every: 30_000), 40_000, [log("Brake Pad Replacement", 39_000)]), .noRecord)
check("inspecting coolant isn't replacing it", item(svc("Engine coolant", every: 30_000), 40_000, [log("Engine coolant", 39_000, note: "Checked — all good")]), .noRecord)
check("'Not checked' counts for nothing", item(svc("Drive belt", "inspect", every: 30_000), 40_000, [log("Drive belt", 39_000, note: "Not checked")]), .noRecord)
check("'Checked' counts as an inspection", item(svc("Drive belt", "inspect", every: 30_000), 40_000, [log("Drive belt", 39_000, note: "Checked — all good")]), .onTrack, 69_000)
check("one entry for two services", item(svc("Tire rotation", "rotate", every: 5_000), 40_000, [log("Oil change and tire rotation", 39_000)]), .onTrack, 44_000)
check("coolant isn't inverter coolant", item(svc("Inverter coolant", every: 30_000), 40_000, [log("Coolant Flush", 39_000)]), .noRecord)
check("if equipped", item(svc("Transfer case fluid (if equipped)", every: 30_000), 40_000, [log("Transfer case fluid (if equipped)", 39_000)]), .onTrack, 69_000)
check("another car's log is ignored", {
    var other = log("Oil Change", 41_000); other.vehicleId = UUID(); return item(oil, 42_000, [other])
}(), .noRecord)

// Look-overs, worded as Toyota's guide does
let never = answer("Transmission Fluid", 0, ServiceLog.neverDoneNote)
check("small look-over isn't worth asking about", item(svc("Exhaust pipes and mountings", "inspect", every: 15_000), 20_000), .onTrack, 30_000)
check("brakes are", item(svc("Brake linings/drums and brake pads/discs", "inspect", every: 5_000), 20_000), .noRecord)
check("belts are", item(svc("Drive belts", "inspect", every: 15_000), 20_000), .noRecord)
check("cooler hoses aren't transmission fluid", item(svc("Automatic transmission fluid cooler hoses and connections", "inspect", every: 15_000), 20_000, [never]), .onTrack, 30_000)
check("never changed isn't never inspected", item(svc("Transmission fluid", "inspect", every: 15_000), 20_000, [never]), .onTrack, 30_000)
check("brake booster pump isn't the brakes", item(svc("Vacuum pump for brake booster", every: 30_000), 40_000, [log("Brake Pad Replacement", 39_000)]), .noRecord)

check("hyphens and other wordings", item(svc("Engine Air-Cleaner Element", every: 30_000), 40_000, [log("Air Filter Replacement", 39_000)]), .onTrack, 69_000)
check("pads listed with hoses are still brakes", item(svc("Brake Pads, Rotors, and Hoses", "inspect", every: 10_000), 40_000), .noRecord)

check("steering gearbox isn't the transmission", item(svc("Steering Gearbox", every: 15_000), 40_000, [log("Transmission Fluid", 39_000)]), .noRecord)

// Schedule shapes
let coolant = svc("Engine coolant", every: 50_000, first: 100_000, type: "recurring_after_first")
check("first time later than the repeat", item(coolant, 60_000), .onTrack, 100_000)
check("done early keeps the first mileage", item(coolant, 60_000, [log("Coolant Flush", 30_000)]), .onTrack, 100_000)
check("then repeats", item(coolant, 110_000, [log("Coolant Flush", 101_000)]), .onTrack, 151_000)
check("one-time, done", item(svc("Timing belt", first: 90_000, type: "one_time"), 95_000, [log("Timing belt", 91_000)]), .onTrack)
check("time only gets no status", item(svc("Brake fluid", months: 36), 90_000), nil)
check("dashboard gets no status", item(svc("Spark plugs", timing: .dashboard), 90_000), nil)

// The logbook's next visit
func next(_ miles: Int, _ schedule: [OEMScheduleItemInput], _ logs: [ServiceLog]) -> Int? {
    var plan = ServicePlanBuilder.build(items: schedule, currentMileage: miles)
    plan.visitsDone = ServiceStatus.visitsDone(plan.milestones, logs: logs)
    return plan.upcomingMilestones.first?.mileage
}
func checkNext(_ what: String, _ got: Int?, _ want: Int?) {
    if got != want { failures += 1 }
    print("\(got == want ? "ok  " : "FAIL") \(what)" + (got == want ? "" : ": got \(got ?? -1)"))
}
func visit(_ name: String, _ miles: Int, for scheduled: Int) -> ServiceLog { var l = log(name, miles); l.scheduledMileage = scheduled; return l }
let plan = [svc("Oil & filter change", every: 7_500), svc("Tire rotation", "rotate", every: 7_500), svc("Brake inspection", "inspect", every: 7_500)]
let oldVisit = [log("Oil & filter change", 22_100), log("Tire rotation", 22_100), log("Brake inspection", 22_100, note: "Not checked")]
checkNext("nothing logged", next(22_000, plan, []), 22_500)
// A single line or an unchecked inspection is no longer a completed milestone.
checkNext("early oil alone leaves other work", next(22_000, plan, [visit("Oil & filter change", 22_100, for: 22_500)]), 22_500)
checkNext("late oil alone leaves other work", next(22_000, plan, [visit("Oil & filter change", 27_000, for: 22_500)]), 22_500)
checkNext("legacy unchecked inspection remains due", next(22_000, plan, oldVisit), 22_500)
for miles in [22_100, 27_000] {
    let complete = plan.map { entry in
        var line = visit(entry.name, miles, for: 22_500)
        if entry.action.isInspection { line.notes = "Checked — all good" }
        return line
    }
    checkNext("all work logged moves on once", next(22_000, plan, complete), 30_000)
}
checkNext("only part of it done elsewhere", next(22_000, plan, [log("Oil change", 22_100)]), 22_500)
checkNext("the last visit's log isn't this one's", next(16_000, plan, oldVisit.map { var l = $0; l.mileage = 15_200; return l }), 22_500)
checkNext("a setup answer isn't a visit", next(22_000, [plan[0]], [answer("Oil Change", 22_000)]), 22_500)
checkNext("another visit's log doesn't count", next(22_000, plan, [visit("Oil & filter change", 15_000, for: 15_000)]), 22_500)

// How many of a visit's items were done
func checkCount(_ what: String, _ schedule: [OEMScheduleItemInput], _ logs: [ServiceLog], _ want: Int) {
    let visit = ServicePlanBuilder.build(items: schedule, currentMileage: 22_000).milestones.first { $0.mileage == 22_500 }!
    checkNext(what, ServiceStatus.servicedCount(visit, logs: logs), want)
}
func inspected(_ name: String, _ note: String) -> ServiceLog { var l = visit(name, 22_100, for: 22_500); l.notes = note; return l }
let oilAndTires = [visit("Oil & filter change", 22_100, for: 22_500), visit("Tire rotation", 22_100, for: 22_500)]
checkCount("'Not checked' isn't counted", plan, oilAndTires + [inspected("Brake inspection", "Not checked")], 2)
checkCount("'Checked' is counted", plan, oilAndTires + [inspected("Brake inspection", "Checked — all good")], 3)
checkCount("needing attention is counted", plan, oilAndTires + [inspected("Brake inspection", "Checked — needs attention")], 3)
checkCount("a removed item isn't counted", plan, oilAndTires, 2)
checkCount("nor is 'Not checked' in a visit saved before", plan, oldVisit, 2)
let both = [svc("Drive belt", every: 7_500), svc("Drive belt", "inspect", every: 7_500)]
checkCount("replaced, but its inspection not checked", both, [visit("Drive belt", 22_100, for: 22_500), inspected("Drive belt", "Not checked")], 1)

// Renaming a logged service
func renamed(_ l: ServiceLog, _ name: String) -> ServiceLog { var l = l; l.rename(to: name); return l }
func checkCategory(_ what: String, _ log: ServiceLog, _ want: ServiceCategory) {
    if log.category != want { failures += 1 }
    print("\(log.category == want ? "ok  " : "FAIL") \(what)" + (log.category == want ? "" : ": got \(log.category.rawValue)"))
}
var plannedOil = visit("Oil & filter change", 22_100, for: 22_500); plannedOil.category = .oil
let mobil = renamed(plannedOil, "Mobil 1 0W-20")
checkCount("a renamed service still counts toward its visit", plan, [mobil, oilAndTires[1]], 2)
checkCount("renamed twice", plan, [renamed(mobil, "Full synthetic")], 1)
checkCount("a renamed inspection still counts", plan, [renamed(inspected("Brake inspection", "Checked — all good"), "Pads looked at")], 1)
checkCount("renamed, but not checked", plan, [renamed(inspected("Brake inspection", "Not checked"), "Pads looked at")], 0)
checkNext("renamed back to the plan's name", renamed(mobil, "Oil & filter change") == plannedOil ? 1 : 0, 1)
checkCategory("a planned service keeps its category when the new name says nothing", mobil, .oil)
checkCategory("the category follows the new name", renamed(log("Misc", 40_000), "Coolant flush"), .cooling)
checkCategory("also away from the old one", renamed(renamed(log("Misc", 40_000), "Coolant flush"), "Smog check"), .general)
check("a better name counts toward what's due", item(oil, 42_000, [renamed(log("Misc", 41_000), "Oil change")]), .onTrack, 46_000)
check("a name that says nothing doesn't", item(oil, 42_000, [renamed(log("Oil change", 41_000), "Misc")]), .noRecord)

// How long ago the odometer was updated: calendar days, not hours
func checkAgo(_ what: String, _ updated: String?, _ now: String, _ want: String?, phoneIn zone: String = "America/Chicago") {
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "America/Chicago")!
    let parser = DateFormatter(); parser.locale = Locale(identifier: "en_US_POSIX")
    parser.calendar = calendar; parser.timeZone = calendar.timeZone; parser.dateFormat = "yyyy-MM-dd HH:mm"
    var c = car(31_000); c.mileageUpdatedAt = updated.map { parser.date(from: $0)! }
    let moment = parser.date(from: now)!
    calendar.timeZone = TimeZone(identifier: zone)! // times above are Chicago's; the phone may be elsewhere
    let got = c.mileageUpdatedAgo(now: moment, calendar: calendar)
    if got != want { failures += 1; print("FAIL \(what): got \(got ?? "nothing")") } else { print("ok   \(what)") }
}
checkAgo("updated this morning", "2026-12-27 00:05", "2026-12-27 23:55", "today")
checkAgo("late last night is yesterday", "2026-12-26 23:00", "2026-12-27 08:00", "yesterday")
checkAgo("two dates ago, under 48 hours", "2026-12-25 23:00", "2026-12-27 08:00", "2 days ago")
checkAgo("over a week stays in days", "2026-12-17 12:00", "2026-12-27 08:00", "10 days ago")
checkAgo("across the new year", "2026-12-30 12:00", "2027-01-02 08:00", "3 days ago")
checkAgo("across the clocks changing", "2026-03-07 12:00", "2026-03-09 00:30", "2 days ago")
checkAgo("clock set back since", "2026-12-28 12:00", "2026-12-27 08:00", "today")
checkAgo("one Chicago day, but past midnight in between in London", "2026-12-26 17:00", "2026-12-26 19:00", "yesterday", phoneIn: "Europe/London")
checkAgo("overnight in Chicago, same day in Honolulu", "2026-12-26 23:00", "2026-12-27 01:00", "today", phoneIn: "Pacific/Honolulu")
checkAgo("5 days, then opened in Tokyo", "2026-12-21 20:00", "2026-12-26 20:00", "5 days ago", phoneIn: "Asia/Tokyo")
checkAgo("never recorded", nil, "2026-12-27 08:00", nil)

// Ids and older saved data
let savedBefore = #"{"id":"49C87D89-03C4-450C-9DBB-9E11E5FFD003","vehicleId":"49C87D89-03C4-450C-9DBB-9E11E5FFD003","name":"Oil","date":0,"mileage":1,"cost":0,"category":"Oil"}"#
if (try? JSONDecoder().decode(ServiceLog.self, from: Data(savedBefore.utf8))) == nil { failures += 1; print("FAIL older saved logs load") } else { print("ok   older saved logs load") }
let ids = (0..<2).map { _ in ServiceStatus.items(for: car(42_000), schedule: [oil, trans, oil], logs: []).map(\.id) }
if ids[0] != ids[1] || Set(ids[0]).count != 3 { failures += 1; print("FAIL ids are stable and unique") } else { print("ok   ids are stable and unique") }

// Honda and Acura: the dashboard decides, so mileages are what dealers usually say
func ok(_ what: String, _ passed: Bool) { if !passed { failures += 1 }; print("\(passed ? "ok  " : "FAIL") \(what)") }
let estimate = "Estimate, not from Honda"
func typical(_ name: String, _ action: String = "replace", every: Int?, first: Int? = nil, category: String = "") -> OEMScheduleItemInput {
    .make(name: name, action: action, category: category, type: every == nil ? "one_time" : "recurring", intervalMiles: every,
          firstDueMiles: first ?? every, subsequentIntervalMiles: nil, note: estimate, typicalMileageNote: estimate)
}
let hondaTires = typical("Tire rotation", "rotate", every: 7_500), hondaCoolant = typical("Engine coolant", every: nil, first: 120_000)
let hondaRange = OEMScheduleItemInput.make(name: "Transmission fluid", action: "replace", category: "", type: "recurring", intervalMiles: nil,
                                           firstDueMiles: nil, subsequentIntervalMiles: nil, timing: .dashboard, rangeMiles: [30_000, 90_000])
let hondaBrakeFluid = OEMScheduleItemInput.make(name: "Brake fluid", action: "replace", category: "", type: "recurring", intervalMiles: nil,
                                                firstDueMiles: nil, subsequentIntervalMiles: nil, intervalMonths: 36, timing: .dashboard)
var ranged = hondaTires; ranged.rangeMiles = [5_000, 10_000]
ok("an estimate with a range shows it", ranged.typicalIntervalText == "Typical interval: 5,000–10,000 miles")
var rangedOnce = hondaCoolant; rangedOnce.rangeMiles = [30_000, 60_000]
ok("a one-time estimate's range is for later changes", rangedOnce.typicalIntervalText == "Typical interval after this: 30,000–60,000 miles")
let unconfirmedOil = OEMScheduleItemInput.make(name: "Oil & filter change", action: "replace", category: "oil", type: "recurring",
    intervalMiles: 5_000, firstDueMiles: 5_000, subsequentIntervalMiles: nil,
    note: OEMScheduleItemInput.unconfirmedMileageNote)
ok("an oil mileage nobody confirmed says so", unconfirmedOil.typicalIntervalText == "Typical mileage, not confirmed for your car")
ok("no range, nothing to show", hondaTires.typicalIntervalText == nil && hondaRange.typicalIntervalText == nil)
let civic = [typical("Oil & filter change", every: 7_500, category: "oil"), hondaTires, typical("Engine air filter", every: 30_000),
             typical("Spark plugs", every: 100_000), hondaCoolant, hondaRange, hondaBrakeFluid]
let civicItems = ServiceStatus.items(for: car(101_000), schedule: civic, logs: [])
ok("no history: nothing is called overdue", civicItems.count == 5 && !civicItems.contains { $0.status == .overdue })
check("no history: tire rotation is 'no record'", item(hondaTires, 100_000), .noRecord)
check("a known rotation can become overdue", item(hondaTires, 100_000, [log("Tire Rotation", 90_000)]), .overdue, 97_500)
check("coolant comes up at 120,000", item(hondaCoolant, 119_000), .dueSoon, 120_000)
check("coolant done: no made-up next mileage", item(hondaCoolant, 125_000, [log("Coolant Flush", 120_500)]), .onTrack)
ok("every estimate says so", civicItems.allSatisfy { $0.description.contains(estimate) })
check("a range gives no status", item(hondaRange, 100_000), nil)
let civicPlan = ServicePlanBuilder.build(items: civic, currentMileage: 100_000)
ok("timeline: next is 105,000, then 112,500 and 120,000", Array(civicPlan.upcomingMilestones.map(\.mileage).prefix(3)) == [105_000, 112_500, 120_000])
ok("timeline: 120,000 has oil, tires, air filter and coolant", civicPlan.milestones.first { $0.mileage == 120_000 }?.items.count == 4)
ok("timeline: ranges and time limits stay off it", !civicPlan.milestones.flatMap(\.items).contains { ["Transmission fluid", "Brake fluid"].contains($0.name) })
ok("brake fluid shows the guide's limit", hondaBrakeFluid.timeIntervalText == "At least every 3 years")
// A 2012 Accord with only spark plugs and coolant on record: Home said the next service was at 244,483.
let accord = [typical("Oil & filter change", every: 7_500, category: "oil"), hondaTires, typical("Engine air filter", every: 30_000),
              typical("Spark plugs", every: 100_000), hondaCoolant, hondaRange, hondaBrakeFluid]
func next(_ miles: Int, _ logs: [ServiceLog] = []) -> Int? {
    ServiceStatus.next(in: ServiceStatus.items(for: car(miles), schedule: accord, logs: logs))?.mileage
}
let plugsAndCoolant = [log("Spark plug replacement", 144_483), log("Coolant flush", 144_483)]
ok("next service: services with no record count", next(144_483, plugsAndCoolant) == 150_000)
ok("next service: same as the logbook",
   next(144_483, plugsAndCoolant) == ServicePlanBuilder.build(items: accord, currentMileage: 144_483).upcomingMilestones.first?.mileage)
ok("next service: nothing on record", next(144_483) == 150_000)
ok("next service: past the end of the logbook", next(156_000, plugsAndCoolant) == 157_500)
ok("next service: overdue comes first", next(144_483, plugsAndCoolant + [log("Oil change", 130_000)]) == 137_500)
ok("next service: everything on record counts from when it was done",
   next(144_483, plugsAndCoolant + ["Oil change", "Tire rotation", "Engine air filter"].map { log($0, 144_483) }) == 151_983)
check("no record still has no due mileage", item(hondaTires, 144_483), .noRecord)
let savedSchedule = #"{"name":"Tire rotation","action":"rotate","category":"tires","type":"recurring","severeOnly":false,"timing":"dashboard"}"#
ok("older saved schedules load", (try? JSONDecoder().decode(OEMScheduleItemInput.self, from: Data(savedSchedule.utf8)))?.timing == .dashboard)

// Every item in the guide. The schedule is the real one our lookup saved for a 2019 Charger R/T.
let chargerFile = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("charger-2019.json")
let charger = Vehicle(id: id, year: 2019, make: "Dodge", model: "Charger", mileage: 79_000, color: "", healthScore: 0,
                      maintenanceCurrent: 0, maintenanceTotal: 0, usage: [], conditions: [], annualMileage: "10k-15k")
let chargerFound = try JSONDecoder().decode(CarScheduleService.Found.self, from: Data(contentsOf: chargerFile))
let chargerItems = AIMaintenanceAnalyzer.analyze(found: chargerFound, vehicle: charger).schedule
let chargerPlan = ServicePlanBuilder.build(items: chargerItems, currentMileage: 79_000)
func visit(_ miles: Int, in plan: ServicePlan = chargerPlan) -> ServicePlanMilestone { plan.milestones.first { $0.mileage == miles }! }
func names(_ items: [ServicePlanItem]) -> Set<String> { Set(items.map { $0.name.lowercased() }) }
let at80 = visit(80_000), at90 = visit(90_000)
ok("80,000: \(names(at80.services).sorted())", at80.services.map(\.action) == [.replace, .replace, .rotate, .adjust])
ok("80,000: 4 services and 7 inspections", at80.summary == "4 services and 7 inspections")
ok("80,000: \(names(at80.inspections).sorted())", ["brake", "battery", "cooling", "exhaust", "suspension", "tie rod", "rear axle"]
    .allSatisfy { part in at80.inspections.contains { $0.name.lowercased().contains(part) } })
ok("the longest distance is said once, on the oil change", at80.items.filter { $0.note?.contains("At most every 10,000 miles") == true }.map(\.name) == ["Oil & filter change"])
ok("90,000: oil, engine air filter and rotation", at90.services.map(\.action) == [.replace, .replace, .rotate])
ok("90,000: CV joints, but not the 20,000-mile checks",
   at90.inspections.contains { $0.name.contains("CV") } && !at90.inspections.contains { $0.name.lowercased().contains("suspension") })
ok("no all-wheel-drive rows on a rear-wheel-drive car", !chargerItems.contains { $0.name.lowercased().contains("transfer") || $0.name.lowercased().contains("front axle") })
ok("severe-driving rows stay out", !chargerPlan.milestones.contains { $0.mileage == 4_000 })
ok("monthly checks go by time", chargerItems.contains { $0.name.lowercased().contains("tire") && $0.timeIntervalText == "Every month" })
let small = ["parking", "park brake", "battery", "exhaust"]
ok("nothing small is 'No record'", !ServiceStatus.items(for: charger, schedule: chargerItems, logs: []).contains { item in
    item.status == .noRecord && small.contains { item.name.lowercased().contains($0) }
})

// The schedule those owners had before, and the visit they logged from it.
var oldFound = chargerFound
oldFound.items = nil; oldFound.format = nil
let oldItems = AIMaintenanceAnalyzer.analyze(found: oldFound, vehicle: charger).schedule
let oldPlan = ServicePlanBuilder.build(items: oldItems, currentMileage: 79_000)
func planned(_ item: ServicePlanItem, _ miles: Int, daysAgo: Double) -> ServiceLog {
    var l = log(item.name, miles, daysAgo: daysAgo, note: item.action.isInspection ? InspectionNote.good : nil); l.scheduledMileage = miles
    return l
}
enum InspectionNote { static let good = ServiceLog.checkedNotePrefix + "all good" }
let logged70 = visit(70_000, in: oldPlan).dueItems.map { planned($0, 70_000, daysAgo: 200) }
let fuller = OEMScheduleItemInput.marking(chargerItems, addedSince: oldItems, on: .now)
let fullerPlan = ServicePlanBuilder.build(items: fuller, currentMileage: 79_000)
ok("only the new items are dated", fuller.filter { $0.addedOn != nil }.count == chargerItems.count - oldItems.count)
ok("a past visit still counts as complete", {
    let shown = ServiceStatus.asLogged(visit(70_000, in: fullerPlan), logs: logged70)
    return ServiceStatus.servicedCount(shown, logs: logged70) == shown.dueItems.count && shown.dueItems.count == logged70.count
}())
let loose70 = logged70.map { l in var l = l; l.scheduledMileage = nil; return l }
ok("so does one logged without its mileage", ServiceStatus.visitsDone(fullerPlan.milestones, logs: loose70) == ServiceStatus.visitsDone(oldPlan.milestones, logs: loose70)
    && ServiceStatus.visitsDone(fullerPlan.milestones, logs: loose70).contains(70_000))
let logged80 = visit(80_000, in: fullerPlan).dueItems.map { planned($0, 80_000, daysAgo: 0) }
ok("a new visit counts every item", ServiceStatus.servicedCount(ServiceStatus.asLogged(visit(80_000, in: fullerPlan), logs: logged80), logs: logged80) == 11)
let again = OEMScheduleItemInput.marking(chargerItems, addedSince: fuller, on: .now.addingTimeInterval(86_400))
ok("a later refresh keeps the first date", again.map(\.addedOn) == fuller.map(\.addedOn))
ok("dates survive saving", (try? JSONDecoder().decode([OEMScheduleItemInput].self, from: JSONEncoder().encode(fuller)))?.filter { $0.addedOn != nil }.count == fuller.filter { $0.addedOn != nil }.count)

// Shapes other guides have
func found(_ items: String, oil: String = #"{"due":"miles","first_miles":5000,"every_miles":5000}"#) -> [OEMScheduleItemInput] {
    let json = #"{"source":"carmaker","label":null,"guides":{},"format":2,"services":{"engine_oil":\#(oil)},"items":[\#(items)]}"#
    return AIMaintenanceAnalyzer.analyze(found: try! JSONDecoder().decode(CarScheduleService.Found.self, from: Data(json.utf8)), vehicle: charger).schedule
}
let twoJobs = found(#"{"name":"Sunroof","action":"clean","category":"general","due":"miles","first_miles":10000,"every_miles":10000},{"name":"Sunroof","action":"lubricate","category":"general","due":"miles","first_miles":10000,"every_miles":10000},{"name":"Sunroof","action":"inspect","category":"general","due":"miles","first_miles":10000,"every_miles":10000}"#)
ok("cleaning, lubricating and checking one part are three items", Set(twoJobs.dropFirst().map(\.name)).count == 2 && twoJobs.count == 4)
let maybe = ServicePlanBuilder.build(items: found(#"{"name":"Propeller shaft","action":"inspect","category":"suspension","due":"miles","first_miles":5000,"every_miles":5000,"only_for":"AWD"}"#), currentMileage: 0).milestones[0]
ok("a row for some cars isn't counted as due", maybe.summary == "1 service" && maybe.possibleInspections.first?.note == "Only for: AWD")
ok("'all applicable vehicles' is put in plain words", found(#"{"name":"Sunroof","action":"test","category":"general","due":"miles","first_miles":5000,"every_miles":5000,"only_for":"All Applicable Vehicles"}"#).last?.note == "Only if your car has this")
let perOil = #"{"name":"Battery","action":"inspect","category":"battery","due":"oil_change","oil_changes":2}"#
ok("every second oil change", found(perOil).last?.resolvedFirstDueMiles == 10_000)
ok("even when the dashboard decides the oil", found(perOil, oil: #"{"due":"dashboard_reminder"}"#).last?.resolvedFirstDueMiles == 15_000)
ok("dashboard codes keep their name", found(#"{"name":"Valve clearance","action":"inspect","category":"engine","due":"dashboard","when":"4"}"#).last?.when == "Service 4")
ok("no mileage is made up", found(#"{"name":"Fuel filter","action":"inspect","category":"filters","due":"unknown"}"#).last?.timing == .unknown)
ok("a one-time item happens once", ServicePlanBuilder.build(items: found(#"{"name":"Belt","action":"replace","category":"belts","due":"miles","first_miles":40000,"every_miles":null,"one_time":true}"#), currentMileage: 0)
    .milestones.filter { $0.items.contains { $0.name == "Belt" } }.map(\.mileage) == [40_000])


let boundaries: [(Int, Int, MileageGauge.State, Int)] = [
    (47_230, 0, .upcoming, 2770), (49_499, 0, .upcoming, 501),
    (49_500, 0, .soon, 500), (49_999, 0, .soon, 1), (50_000, 0, .due, 0),
    (50_001, 0, .overdue, 1), (50_420, 0, .overdue, 420),
    (47_230, 30, .outdated, 2770), (50_420, 30, .overdue, 420),
    (49_500, 31, .soon, 500), (50_000, 30, .due, 0), (47_230, 29, .upcoming, 2770)
]
for (miles, days, state, delta) in boundaries {
    let gauge = MileageGauge(current: miles, start: 45_000, target: 50_000, age: days)!
    ok("gauge \(miles) age \(days)", gauge.state == state && gauge.miles == delta &&
       abs(gauge.fraction - min(1, Double(miles - 45_000) / 5000)) < 0.00001)
}
ok("missing target", MileageGauge(current: 1, start: 0, target: nil, age: nil) == nil)
ok("invalid interval", MileageGauge(current: 1, start: 2, target: 2, age: nil)?.fraction == 0)
ok("before interval", MileageGauge(current: 1, start: 2, target: 3, age: nil)?.fraction == 0)
func book(_ vehicle: Vehicle, _ entries: [OEMScheduleItemInput], _ lines: [ServiceLog] = []) -> LogbookSchedule {
    LogbookSchedule(plan: ServicePlanBuilder.build(items: entries, currentMileage: vehicle.mileage),
                    entries: entries, vehicle: vehicle, logs: lines)
}
var tracked = car(50_420)
tracked.serviceTrackingStart = 47_230
tracked.mileageUpdatedAt = Date(timeIntervalSince1970: 1_780_000_000)
let restored = try JSONDecoder().decode(Vehicle.self, from: JSONEncoder().encode(tracked))
let tire = svc("Tire rotation", "rotate", every: 5000)
let checks = [svc("Battery", "inspect", every: 5000), svc("Hoses", "check", every: 5000)]
let work = [oil, tire]
let untouched = book(restored, work)
ok("restart preserves timestamp and overdue milestone", restored.mileageUpdatedAt == tracked.mileageUpdatedAt &&
   untouched.upcomingMilestones.first?.mileage == 50_000 && untouched.intervalStart == 45_000)
ok("unknown history starts at saved mileage", book(car(50_420), work).upcomingMilestones.first?.mileage == 55_000)
ok("exact boundary", book(car(50_000), work).upcomingMilestones.first?.mileage == 50_000)
ok("no inspection", untouched.upcomingMilestones.first?.summary == "2 services")
ok("one inspection", book(tracked, work + [checks[0]]).upcomingMilestones.first?.summary == "2 services and 1 inspection")
ok("multiple inspections", book(tracked, checks).upcomingMilestones.first?.summary == "2 inspections")
let nextVisit = book(tracked, [oil, svc("Spark plugs", every: 5000), svc("Lights", "test", every: 5000)] + checks)
ok("next service names replacements", nextVisit.upcomingMilestones.first?.nextServiceSummary == "2 replacements and 3 inspections")
ok("next service excludes conditional checks", maybe.nextServiceSummary == "1 replacement")
ok("next service keeps mixed work together", at80.nextServiceSummary == "4 services and 7 inspections")
let partial = [visit("Battery", 50_420, for: 50_000), visit("Hoses", 50_420, for: 50_000)]
var results = partial
results[0].notes = "Checked — needs attention"
results[1].notes = ServiceLog.notCheckedNote
let saved = try JSONDecoder().decode([ServiceLog].self, from: JSONEncoder().encode(results))
let outstanding = book(restored, checks, saved)
ok("an unchecked inspection stays in history and comes up next time", outstanding.records[50_000]?.map(\.notes) == results.map(\.notes)
   && outstanding.upcomingMilestones.first?.mileage == 55_000
   && Set(outstanding.upcomingMilestones.first?.items.map(\.name) ?? []) == ["Battery", "Hoses"])
for scan in [false, true] {
    var line = log("Oil Change", 50_420)
    line.isFromReceiptScan = scan
    let partialBook = book(tracked, work, [line])
    ok("partial, scan \(scan)", partialBook.upcomingMilestones.first?.items.map(\.name) == ["Tire rotation"])
    let repeatBook = book(tracked, [oil], [line])
    ok("late recurring service", repeatBook.upcomingMilestones.first?.mileage == 55_420 && repeatBook.intervalStart == 50_420)
    line.vehicleId = UUID()
    ok("other car ignored", book(tracked, [oil], [line]).upcomingMilestones.first?.mileage == 50_000)
}
ok("early repeat", book(tracked, [oil], [visit(oil.name, 49_700, for: 50_000)]).upcomingMilestones.first?.mileage == 54_700)
ok("no dashboard countdown", book(tracked, [svc("Oil", timing: .dashboard)]).upcomingMilestones.isEmpty)
let timed = svc("Brake fluid", months: 12)
ok("known time limit", ServiceStatus.timeDue(timed, logs: [log("Brake fluid", 1000, daysAgo: 400)]))
ok("no assumed deadline", !ServiceStatus.timeDue(timed, logs: []))
ok("flush label", ServiceAction.normalize("Flush").displayText == "FLUSH")

// Feed recognized rows to the app's receipt parser, then project its confirmed lines.
let receiptRows = [["Mission Auto"], ["Mileage 50,420"], ["Oil & filter change", "$89.00"],
                   ["RECOMMENDED / NOT PERFORMED"], ["Tire rotation"], ["Total paid", "$89.00"]]
let parsedReceipt = ReceiptParser.parse(receiptRows.map { columns in
    ReceiptRow(cells: columns.enumerated().map { i, text in
        ReceiptRow.Cell(text: text, midX: i == 0 ? 0.2 : 0.9, height: 0.03)
    })
})
let scanned = parsedReceipt.services.map { service in
    var line = log(service.name, parsedReceipt.mileage ?? 0)
    line.cost = service.cost ?? 0
    line.isFromReceiptScan = true
    return line
}
ok("receipt leaves recommended rotation due", parsedReceipt.mileage == 50_420 &&
   scanned.reduce(0) { $0 + $1.cost } == 89 &&
   book(tracked, work, scanned).upcomingMilestones.first?.items.map(\.name) == ["Tire rotation"])
ok("replacement counts as service", book(tracked, [oil]).upcomingMilestones.first?.summary == "1 service")
ok("unconfirmed mileage is an estimate", unconfirmedOil.isMileageEstimate)
ok("estimated milestone at odometer does not become due", book(car(100_000), civic).upcomingMilestones.first?.mileage == 105_000)

let legacyPartial = book(car(50_420), work, [visit(oil.name, 50_010, for: 50_000)])
ok("known legacy partial visit remains due", legacyPartial.upcomingMilestones.first?.mileage == 50_000 &&
    legacyPartial.upcomingMilestones.first?.items.map(\.name) == ["Tire rotation"])
let fixed = [svc("First check", "inspect", first: 45_000, type: "one_time"),
             svc("Valve clearance", "adjust", first: 50_000, type: "one_time"),
             svc("Spark plugs", first: 55_000, type: "one_time")]
ok("fixed interval starts at prior milestone", book(tracked, fixed).intervalStart == 45_000)
ok("fixed milestone stays fixed after late work", book(tracked, fixed, [visit("Valve clearance", 50_420, for: 50_000)]).upcomingMilestones.first?.mileage == 55_000)
ok("fixed milestone stays fixed after early work", book(car(49_000), fixed, [visit("Valve clearance", 49_000, for: 50_000)]).upcomingMilestones.first?.mileage == 55_000)

// Moving on from a logged visit, on the real Charger schedule
func dodge(_ miles: Int) -> Vehicle { var v = charger; v.mileage = miles; v.serviceTrackingStart = 79_000; return v }
func chargerVisit(_ items: [ServicePlanItem], at miles: Int, for scheduled: Int, unchecked: Set<String> = []) -> [ServiceLog] {
    items.map { item in
        var line = visit(item.name, miles, for: scheduled)
        if item.action.isInspection { line.notes = unchecked.contains(item.name) ? ServiceLog.notCheckedNote : InspectionNote.good }
        return line
    }
}
func chargerBook(_ miles: Int, _ lines: [ServiceLog]) -> LogbookSchedule { book(dodge(miles), chargerItems, lines) }
let allChecks = Set(at80.inspections.map(\.name))
for miles in [80_000, 95_000] {
    let moved = chargerBook(miles, chargerVisit(at80.dueItems, at: 80_000, for: 80_000, unchecked: allChecks))
    ok("unchecked inspections don't hold 80,000 open, at \(miles)", moved.upcomingMilestones.first?.mileage == 90_000
       && names(moved.upcomingMilestones[0].dueItems) == names(at90.dueItems))
    ok("they stay 'Not checked' in its history, at \(miles)",
       moved.records[80_000]?.filter { $0.notes == ServiceLog.notCheckedNote }.count == allChecks.count)
}
let noRotation = chargerBook(80_000, chargerVisit(at80.dueItems.filter { $0.name != "Tire rotation" }, at: 80_000, for: 80_000, unchecked: allChecks))
ok("a removed service is still due", noRotation.upcomingMilestones.first?.mileage == 80_000
   && noRotation.upcomingMilestones.first?.dueItems.map(\.name) == ["Tire rotation"])
for (done, due) in [(80_420, 90_000), (79_700, 89_700), (81_000, 90_000), (79_000, 89_000)] {
    let first = chargerVisit(at80.dueItems, at: done, for: 80_000)
    let after = chargerBook(done, first)
    ok("done at \(done): one visit at \(due)", after.upcomingMilestones.first?.mileage == due
       && names(after.upcomingMilestones[0].dueItems) == names(at90.dueItems) && after.upcomingMilestones[0].dueItems.count == at90.dueItems.count
       && after.upcomingMilestones[1].mileage >= due + 9_000)
    ok("in the guide's order, from \(done)", after.upcomingMilestones[0].services.map(\.name) == at90.services.map(\.name))
    // Logging that visit closes all of it, and the guide's 90,000 isn't left behind.
    let second = chargerBook(due + 200, first + chargerVisit(after.upcomingMilestones[0].dueItems, at: due + 200, for: due, unchecked: ["CV joints"]))
    ok("then it closes, from \(done)", (second.upcomingMilestones.first?.mileage ?? 0) >= 99_000)
    let later = chargerBook(95_000, first + chargerVisit(after.upcomingMilestones[0].dueItems, at: due + 200, for: due))
    ok("and is in the history once, from \(done)", later.completedMilestones.filter { (85_000...95_000).contains($0.mileage) }.map(\.mileage) == [due])
}
let far = chargerBook(82_500, chargerVisit(at80.dueItems, at: 82_500, for: 80_000))
ok("far apart stays two visits", far.upcomingMilestones.prefix(2).map(\.mileage) == [90_000, 92_500])
ok("the guide's own close visits stay apart", book(car(4_000), [svc("Oil", every: 5_000), svc("Belt", first: 5_500, type: "one_time")])
    .upcomingMilestones.prefix(2).map(\.mileage) == [5_000, 5_500])
// A one-time job and an "only if" one, logged with a visit that was moved a little earlier
let mixed = [svc("Oil", every: 10_000), svc("Belt", first: 90_000, type: "one_time")]
let oilEarly = visit("Oil", 79_700, for: 80_000)
let both90 = book(dodge(79_700), mixed, [oilEarly])
ok("a one-time job joins the visit", both90.upcomingMilestones.first?.mileage == 89_700 && both90.upcomingMilestones[0].items.count == 2)
ok("and isn't asked for again", book(dodge(89_700), mixed, [oilEarly, visit("Oil", 89_700, for: 89_700), visit("Belt", 89_700, for: 89_700)])
    .upcomingMilestones.allSatisfy { !$0.items.contains { $0.name == "Belt" } })
var onlyIf = svc("Filter", every: 10_000); onlyIf.conditional = true; onlyIf.note = "Only if dusty"
ok("an 'only if' job doesn't hold a visit open", book(dodge(79_700), [mixed[0], onlyIf], [oilEarly]).upcomingMilestones.first?.mileage == 89_700)
// Checked last time, not this time
let hoses = svc("Hoses", "inspect", every: 10_000)
func hosesAt(_ miles: Int, _ note: String) -> ServiceLog { var l = visit("Hoses", miles, for: miles); l.notes = note; return l }
ok("checked at 70,000 but not at 80,000: next is 90,000", book(dodge(80_000), [hoses], [hosesAt(70_000, InspectionNote.good), hosesAt(80_000, ServiceLog.notCheckedNote)])
    .upcomingMilestones.first?.mileage == 90_000)

// Overdue work is listed once, in one visit
func overdueVisits(_ b: LogbookSchedule, at miles: Int) -> [ServicePlanMilestone] { b.upcomingMilestones.filter { $0.mileage <= miles } }
var neverOil = answer("Oil Change", 0); neverOil.notes = ServiceLog.neverDoneNote
let oilOnce = chargerBook(79_000, [neverOil])
ok("oil never changed is overdue once", overdueVisits(oilOnce, at: 79_000).map(\.mileage) == [10_000]
   && oilOnce.upcomingMilestones[0].dueItems.map(\.name) == ["Oil & filter change"])
ok("and not due again 1,000 miles later", oilOnce.upcomingMilestones[1].mileage == 80_000
   && !oilOnce.upcomingMilestones[1].items.contains { $0.category == "oil" }
   && oilOnce.upcomingMilestones[2].mileage == 90_000 && oilOnce.upcomingMilestones[2].items.contains { $0.category == "oil" })
for miles in [90_000, 95_000, 99_500, 115_000] {
    let missed = chargerBook(miles, [])
    let late = overdueVisits(missed, at: miles)
    ok("nothing logged by \(miles): one visit to catch up", late.map(\.mileage) == [80_000]
       && Set(late[0].dueItems.map { $0.name + $0.action.rawValue }).count == late[0].dueItems.count
       && names(late[0].dueItems).isSuperset(of: names(at80.dueItems + at90.dueItems)))
    let caught = chargerBook(miles, chargerVisit(late[0].dueItems, at: miles, for: 80_000))
    ok("logging it clears all of it, at \(miles)", overdueVisits(caught, at: miles).isEmpty)
    let record = caught.completedMilestones.first { $0.mileage == 80_000 }!
    ok("and the history lists all of it, at \(miles)",
       ServiceStatus.servicedCount(record, logs: caught.records[80_000]!) == late[0].dueItems.count && record.dueItems.count == late[0].dueItems.count)
}
let skipsOil = chargerBook(95_000, chargerVisit(overdueVisits(chargerBook(95_000, []), at: 95_000)[0].dueItems.filter { $0.category != "oil" }, at: 95_000, for: 80_000))
ok("only what wasn't done stays overdue", overdueVisits(skipsOil, at: 95_000).flatMap(\.dueItems).map(\.category) == ["oil"])
let lateBelt = [svc("Oil", every: 10_000), svc("Belt", first: 90_000, type: "one_time")]
let beltVisit = overdueVisits(book(dodge(95_000), lateBelt), at: 95_000)
ok("a missed one-time job joins it", beltVisit.map(\.mileage) == [80_000] && beltVisit[0].items.count == 2)
ok("and isn't asked for again once done", book(dodge(95_000), lateBelt, [visit("Oil", 95_000, for: 80_000), visit("Belt", 95_000, for: 80_000)])
    .upcomingMilestones.allSatisfy { $0.mileage > 95_000 && !$0.items.contains { $0.name == "Belt" } })
ok("nothing overdue: nothing changes", chargerBook(79_000, []).upcomingMilestones.prefix(2).map(\.summary)
   == ["4 services and 7 inspections", "3 services and 5 inspections"])

// Home and the logbook agree about missed visits
func home(_ v: Vehicle, _ entries: [OEMScheduleItemInput], _ lines: [ServiceLog] = []) -> [MaintenanceItem] { ServiceStatus.items(for: v, schedule: entries, logs: lines) }
func overdueNames(_ items: [MaintenanceItem]) -> [String] { items.filter { $0.status == .overdue }.map(\.name).sorted() }
func agree(_ what: String, _ v: Vehicle, _ entries: [OEMScheduleItemInput], _ lines: [ServiceLog] = []) {
    let book = LogbookSchedule(vehicle: v, entries: LogbookSchedule.entries(for: v, in: entries), logs: lines)
    let items = home(v, entries, lines)
    let late = book.upcomingMilestones.flatMap(\.dueItems).filter { ($0.dueMileage ?? .max) < v.mileage }.map(\.name).sorted()
    let same = ServiceStatus.next(in: items)?.mileage == book.upcomingMilestones.first?.mileage && overdueNames(items) == late
    ok("Home = logbook: \(what)", same)
    if !same { print("     Home \(ServiceStatus.next(in: items)?.mileage ?? -1) \(overdueNames(items)) | logbook \(book.upcomingMilestones.first?.mileage ?? -1) \(late)") }
}
var aviator = car(55_000); aviator.serviceTrackingStart = 49_000
let aviatorItems = [svc("Oil & filter change", every: 12_500), svc("Cabin air filter", every: 25_000), svc("Tire rotation", "rotate", every: 12_500),
                    svc("Brake inspection", "inspect", every: 12_500), svc("Engine air filter", every: 18_500)]
let missed50 = home(aviator, aviatorItems)
ok("missed 50,000: Home says it was due at 50,000", ServiceStatus.next(in: missed50)?.mileage == 50_000)
ok("missed 50,000: its 4 services are overdue, the others aren't",
   overdueNames(missed50) == ["Brake inspection", "Cabin air filter", "Oil & filter change", "Tire rotation"])
ok("a missed service can be answered", missed50.filter { $0.isMissed == true }.count == 4)
let book55 = book(aviator, aviatorItems)
ok("missed 50,000 is only on the overdue card", book55.upcomingMilestones.first?.mileage == 50_000 && !book55.completedMilestones.contains { $0.mileage >= 49_000 })
ok("visits from before the car was added stay", book55.completedMilestones.map(\.mileage) == [12_500, 18_500, 25_000, 37_000, 37_500])
let logged50 = book55.upcomingMilestones[0].dueItems.map { item -> ServiceLog in
    var line = visit(item.name, 55_000, for: 50_000); if item.action.isInspection { line.notes = InspectionNote.good }; return line
}
ok("logging it clears Home", overdueNames(home(aviator, aviatorItems, logged50)).isEmpty)
ok("and puts it in Previous Services", book(aviator, aviatorItems, logged50).completedMilestones.last?.mileage == 50_000)
var added = car(55_000); added.serviceTrackingStart = 55_000
ok("nothing is overdue for a car just added", overdueNames(home(added, aviatorItems)).isEmpty && home(added, aviatorItems).contains { $0.status == .noRecord })
var addedAt50 = car(50_000); addedAt50.serviceTrackingStart = 50_000
ok("added right at 50,000: to check, not overdue", home(addedAt50, aviatorItems).allSatisfy { $0.isMissed != true && $0.status != .overdue })
for miles in stride(from: 79_000, through: 149_000, by: 2_500) {
    agree("charger \(miles), nothing logged", dodge(miles), chargerItems)
    agree("charger \(miles), oil never", dodge(miles), chargerItems, [neverOil])
    agree("charger \(miles), 80,000 done", dodge(miles), chargerItems, miles < 80_000 ? [] : chargerVisit(at80.dueItems, at: 80_000, for: 80_000))
    agree("charger \(miles), 80,000 unchecked", dodge(miles), chargerItems, miles < 80_000 ? [] : chargerVisit(at80.dueItems, at: 80_000, for: 80_000, unchecked: allChecks))
    if miles >= 90_000 {
        agree("charger \(miles), 90,000 unchecked after a checked 80,000", dodge(miles), chargerItems,
              chargerVisit(at80.dueItems, at: 80_000, for: 80_000) + chargerVisit(at90.dueItems, at: 90_000, for: 90_000, unchecked: Set(at90.inspections.map(\.name))))
    }
    let first = chargerBook(miles, []).upcomingMilestones[0]
    agree("charger \(miles), caught up", dodge(miles), chargerItems, first.mileage > miles ? [] : chargerVisit(first.dueItems, at: miles, for: first.mileage))
    agree("charger \(miles), all but oil", dodge(miles), chargerItems, first.mileage > miles ? [] : chargerVisit(first.dueItems.filter { $0.category != "oil" }, at: miles, for: first.mileage))
}
for miles in stride(from: 49_000, through: 120_000, by: 1_700) {
    var v = aviator; v.mileage = miles
    agree("aviator \(miles)", v, aviatorItems)
    agree("aviator \(miles), loose oil", v, aviatorItems, [log("Oil change", 49_000)])
}

print(failures == 0 ? "\nAll passed" : "\n\(failures) failed")
exit(failures == 0 ? 0 : 1)
