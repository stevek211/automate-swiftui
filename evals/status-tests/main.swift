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
checkNext("done early moves on", next(22_000, plan, [visit("Oil & filter change", 22_100, for: 22_500)]), 30_000)
checkNext("done late moves on once", next(22_000, plan, [visit("Oil & filter change", 27_000, for: 22_500)]), 30_000)
checkNext("done late doesn't skip the one after", next(23_600, plan, [visit("Oil & filter change", 27_000, for: 22_500)]), 30_000)
checkNext("a visit saved before this was kept", next(22_000, plan, oldVisit), 30_000)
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

print(failures == 0 ? "\nAll passed" : "\n\(failures) failed")
exit(failures == 0 ? 0 : 1)
