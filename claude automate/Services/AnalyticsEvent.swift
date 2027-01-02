import Foundation

/// Everything the app tells Amplitude. Kept apart from AnalyticsService so it can be tested without Amplitude.
/// docs/analytics.md lists these: keep the two in step.
///
/// Never add a name, email, VIN, file, document title, shop, price or anything else a person typed.
/// A car's year, make, model and engine are fine.
enum AnalyticsEvent {
    case appLaunched
    case screenViewed(String)
    /// A button that doesn't do anything yet: shows which ones people want.
    case unfinishedFeatureTapped(String)

    // Account
    case onboardingViewed
    case signUpMethodSelected(method: String)   // "apple", "google", "email"
    case emailSignUpStarted
    case emailSignUpCompleted
    case emailSignUpFailed(reason: String)
    case logInCompleted(method: String)
    case logInFailed(method: String, reason: String)
    case onboardingCompleted
    case loggedOut
    case accountDeleted

    // Cars
    case vehicleAdded(Vehicle, usedVIN: Bool, isOnboarding: Bool, count: Int)
    case setupQuestionsAnswered(answered: Int, skipped: Int)
    case vehicleSwitched(count: Int)
    case vehicleRemoved(Vehicle)
    case mileageUpdated(how: MileageSource)

    // Service schedules
    case scheduleRequested(Vehicle, isRetry: Bool)
    case scheduleReady(Vehicle, ScheduleSummary, seconds: Int?)
    case scheduleNotReady(Vehicle, state: String)
    case scheduleImproved(Vehicle, ScheduleSummary)
    case servicePlanViewed(Vehicle, state: String, services: Int)
    case scheduleSourceOpened(type: String)
    case lastDoneAnswered(category: String, answer: String)

    // Logging services
    case receiptPermissionChosen(allowed: Bool)
    case receiptScanStarted(kind: String)
    case receiptRead(kind: String, readBy: String, services: Int, missing: [String])
    case receiptReadFailed(kind: String, triedServer: Bool)
    case serviceLogged(how: LogMethod, categories: [String], hasReceipt: Bool, hasCost: Bool)
    case visitEdited
    case visitDeleted(services: Int)

    // Documents
    case documentAdded(category: String, kind: String)
    case documentOpened(category: String)
    case documentDeleted(category: String)

    // Reevvv Plus
    case paywallViewed(reason: String)
    case paywallAnswered(reason: String, choice: String, plan: String)

    // Learn and Diagnose
    case lessonViewed(lessonId: String)
    case lessonFigureInteracted(lessonId: String, figure: String)
    case guideViewed(type: String, title: String)
    case warningLightViewed(name: String)
    case noiseDiagnosed(location: String, timing: String, sound: String)
    case wontStartGuideViewed
    case wontStartSymptomSelected(symptomId: String)

    // Settings and reminders
    case settingChanged(name: String, value: String)
    case reminderPermissionAnswered(allowed: Bool)
    case reminderOpened

    enum MileageSource: String { case typed, estimateConfirmed = "estimate confirmed", servicePlan = "service plan" }
    enum LogMethod: String { case receipt, manual, servicePlan = "service plan" }

    /// What a schedule gave its owner.
    struct ScheduleSummary {
        /// "carmaker", "neighbor_year", "dealers" or "toyota table".
        let source: String
        let services: Int
        let withMileage: Int
        let withTimeOnly: Int
        /// The car's dashboard decides when.
        let dashboard: Int
        /// We looked and couldn't settle when.
        let unknown: Int

        init(source: String, items: [OEMScheduleItemInput]) {
            func hasMileage(_ item: OEMScheduleItemInput) -> Bool { item.firstDueMiles != nil || item.intervalMiles != nil }
            self.source = source
            services = items.count
            withMileage = items.count { hasMileage($0) }
            withTimeOnly = items.count { !hasMileage($0) && $0.intervalMonths != nil }
            dashboard = items.count { $0.timing == .dashboard }
            unknown = items.count { $0.timing == .unknown }
        }

        var properties: [String: Any] {
            ["source": source, "services": services, "with_mileage": withMileage, "with_time_only": withTimeOnly,
             "dashboard_decides": dashboard, "timing_unknown": unknown]
        }
    }

    /// The name and properties sent. Text is scrubbed, in case an email or VIN ever gets in.
    var payload: (name: String, properties: [String: Any]) {
        let (name, properties) = content
        return (name, properties.mapValues { value in
            if let text = value as? String { return AlertText.scrub(text) }
            if let texts = value as? [String] { return texts.map(AlertText.scrub) }
            return value
        })
    }

    private static func car(_ vehicle: Vehicle) -> [String: Any] {
        ["car": "\(vehicle.year) \(vehicle.make) \(vehicle.model)", "car_year": vehicle.year, "car_make": vehicle.make,
         "car_model": vehicle.model, "car_engine": vehicle.engine ?? "not known"]
    }

    private static func car(_ vehicle: Vehicle, _ more: [String: Any]) -> [String: Any] {
        car(vehicle).merging(more) { _, new in new }
    }

    private var content: (String, [String: Any]) {
        switch self {
        case .appLaunched: ("App Launched", [:])
        case .screenViewed(let screen): ("Screen Viewed", ["screen": screen])
        case .unfinishedFeatureTapped(let feature): ("Unfinished Feature Tapped", ["feature": feature])

        case .onboardingViewed: ("Onboarding Viewed", [:])
        case .signUpMethodSelected(let method): ("Sign Up Method Selected", ["method": method])
        case .emailSignUpStarted: ("Email Sign Up Started", [:])
        case .emailSignUpCompleted: ("Email Sign Up Completed", [:])
        case .emailSignUpFailed(let reason): ("Email Sign Up Failed", ["reason": reason])
        case .logInCompleted(let method): ("Log In Completed", ["method": method])
        case .logInFailed(let method, let reason): ("Log In Failed", ["method": method, "reason": reason])
        case .onboardingCompleted: ("Onboarding Completed", [:])
        case .loggedOut: ("Logged Out", [:])
        case .accountDeleted: ("Account Deleted", [:])

        case .vehicleAdded(let vehicle, let usedVIN, let isOnboarding, let count):
            ("Vehicle Added", Self.car(vehicle, ["used_vin": usedVIN, "onboarding": isOnboarding, "vehicle_count": count]))
        case .setupQuestionsAnswered(let answered, let skipped):
            ("Setup Questions Answered", ["answered": answered, "skipped": skipped])
        case .vehicleSwitched(let count): ("Vehicle Switched", ["vehicle_count": count])
        case .vehicleRemoved(let vehicle): ("Vehicle Removed", Self.car(vehicle))
        case .mileageUpdated(let how): ("Mileage Updated", ["how": how.rawValue])

        case .scheduleRequested(let vehicle, let isRetry): ("Schedule Requested", Self.car(vehicle, ["retry": isRetry]))
        case .scheduleReady(let vehicle, let summary, let seconds):
            ("Schedule Ready", Self.car(vehicle, seconds.map { summary.properties.merging(["wait_seconds": $0]) { _, new in new } } ?? summary.properties))
        case .scheduleNotReady(let vehicle, let state): ("Schedule Not Ready", Self.car(vehicle, ["state": state]))
        case .scheduleImproved(let vehicle, let summary): ("Schedule Improved", Self.car(vehicle, summary.properties))
        case .servicePlanViewed(let vehicle, let state, let services):
            ("Service Plan Viewed", Self.car(vehicle, ["state": state, "services": services]))
        case .scheduleSourceOpened(let type): ("Schedule Source Opened", ["type": type])
        case .lastDoneAnswered(let category, let answer): ("Last Done Answered", ["category": category, "answer": answer])

        case .receiptPermissionChosen(let allowed): ("Receipt Permission Chosen", ["allowed": allowed])
        case .receiptScanStarted(let kind): ("Receipt Scan Started", ["kind": kind])
        case .receiptRead(let kind, let readBy, let services, let missing):
            ("Receipt Read", ["kind": kind, "read_by": readBy, "services": services, "missing": missing])
        case .receiptReadFailed(let kind, let triedServer): ("Receipt Read Failed", ["kind": kind, "tried_server": triedServer])
        case .serviceLogged(let how, let categories, let hasReceipt, let hasCost):
            ("Service Logged", ["how": how.rawValue, "services": categories.count, "categories": Array(Set(categories)).sorted(),
                                "has_receipt": hasReceipt, "has_cost": hasCost])
        case .visitEdited: ("Visit Edited", [:])
        case .visitDeleted(let services): ("Visit Deleted", ["services": services])

        case .documentAdded(let category, let kind): ("Document Added", ["category": category, "kind": kind])
        case .documentOpened(let category): ("Document Opened", ["category": category])
        case .documentDeleted(let category): ("Document Deleted", ["category": category])

        case .paywallViewed(let reason): ("Paywall Viewed", ["reason": reason])
        case .paywallAnswered(let reason, let choice, let plan):
            ("Paywall Answered", ["reason": reason, "choice": choice, "plan": plan])

        case .lessonViewed(let lessonId): ("Lesson Viewed", ["lesson_id": lessonId])
        case .lessonFigureInteracted(let lessonId, let figure):
            ("Lesson Figure Interacted", ["lesson_id": lessonId, "figure": figure])
        case .guideViewed(let type, let title): ("Guide Viewed", ["type": type, "title": title])
        case .warningLightViewed(let name): ("Warning Light Viewed", ["light": name])
        case .noiseDiagnosed(let location, let timing, let sound):
            ("Noise Diagnosed", ["location": location, "timing": timing, "sound": sound])
        case .wontStartGuideViewed: ("Wont Start Guide Viewed", [:])
        case .wontStartSymptomSelected(let symptomId): ("Wont Start Symptom Selected", ["symptom_id": symptomId])

        case .settingChanged(let name, let value): ("Setting Changed", ["setting": name, "value": value])
        case .reminderPermissionAnswered(let allowed): ("Reminder Permission Answered", ["allowed": allowed])
        case .reminderOpened: ("Reminder Opened", [:])
        }
    }
}
