import Foundation

// Checks what the app tells Amplitude: no VIN or email gets through, and a schedule is counted right.

var failures = 0
func check(_ isRight: Bool, _ what: String) {
    print(isRight ? "ok    \(what)" : "WRONG \(what)")
    if !isRight { failures += 1 }
}

let vin = "1HGCM82633A004352"
let car = Vehicle(
    id: UUID(), year: 2019, make: "Honda", model: "CR-V", trim: "EX", mileage: 41_237, color: "Blue", vin: vin, healthScore: 100,
    lastService: nil, nextService: nil, maintenanceCurrent: 0, maintenanceTotal: 0, usage: [], conditions: [], engine: "1.5L 4-cylinder"
)
func item(miles: Int? = nil, months: Int? = nil, timing: OEMScheduleItemInput.Timing? = nil) -> OEMScheduleItemInput {
    OEMScheduleItemInput(
        name: "Service", action: .replace, category: "other", type: .recurring, intervalMiles: miles, firstDueMiles: nil,
        subsequentIntervalMiles: nil, severeOnly: false, intervalMonths: months, timing: timing
    )
}
let items = [item(miles: 5_000), item(miles: 30_000, months: 36), item(months: 36), item(timing: .dashboard), item(timing: .unknown)]

let ready = AnalyticsEvent.scheduleReady(car, .init(source: "carmaker", items: items), seconds: 42).payload
check(ready.name == "Schedule Ready", "the event is named")
check(ready.properties["car"] as? String == "2019 Honda CR-V", "the car is named without a comma in its year")
check(ready.properties["services"] as? Int == 5, "counts every service")
check(ready.properties["with_mileage"] as? Int == 2, "counts services with a mileage")
check(ready.properties["with_time_only"] as? Int == 1, "counts services with only a time")
check(ready.properties["dashboard_decides"] as? Int == 1 && ready.properties["timing_unknown"] as? Int == 1, "counts services without either")
check(ready.properties["wait_seconds"] as? Int == 42, "says how long it took")
check(AnalyticsEvent.scheduleReady(car, .init(source: "carmaker", items: items), seconds: nil).payload.properties["wait_seconds"] == nil,
      "leaves the wait out when it isn't known")

let cars: [AnalyticsEvent] = [
    .vehicleAdded(car, usedVIN: true, isOnboarding: true, count: 1), .vehicleRemoved(car), .scheduleRequested(car, isRetry: false),
    .scheduleNotReady(car, state: "notFound"), .servicePlanViewed(car, state: "ready", services: 5)
]
for event in cars {
    let text = "\(event.payload)"
    check(!text.contains(vin) && !text.contains("41237") && !text.contains("41,237"), "\(event.payload.name) leaves out the VIN and mileage")
}
let scrubbed = "\(AnalyticsEvent.emailSignUpFailed(reason: "sam@example.com \(vin)").payload)"
check(!scrubbed.contains("sam@") && !scrubbed.contains(vin), "an email or VIN that gets in is taken out")

let logged = AnalyticsEvent.serviceLogged(how: .manual, categories: ["Oil", "Tires", "Oil"], hasReceipt: false, hasCost: true).payload.properties
check(logged["services"] as? Int == 3 && logged["categories"] as? [String] == ["Oil", "Tires"], "a visit counts services and lists kinds once")

if failures > 0 { print("\(failures) wrong"); exit(1) }
print("All good")
