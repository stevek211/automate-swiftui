import Foundation
import AmplitudeSwift
import AmplitudeSessionReplay
import AmplitudeSwiftSessionReplayPlugin

// MARK: - Analytics Events

enum AnalyticsEvent {
    case appLaunched
    case onboardingViewed
    case signUpMethodSelected(method: String)   // "apple", "google", "email"
    case emailSignUpStarted
    case emailSignUpCompleted
    case emailSignUpFailed(reason: String)
    case logInCompleted(method: String)         // "apple", "google", "email"
    case onboardingVehicleAdded
    case onboardingCompleted
    case lessonViewed(lessonId: String)
    case lessonFigureInteracted(lessonId: String, figure: String)
    case wontStartGuideViewed
    case wontStartSymptomSelected(symptomId: String)
    case tabViewed(tab: String)
    case serviceLogged(source: String, serviceCount: Int, hasReceipt: Bool) // "manual", "scan", "service_plan"
    case receiptScanStarted(fileType: String)                       // "photo", "pdf"
    case receiptScanCompleted(fileType: String, usedOpenAI: Bool)
    case receiptScanFailed(fileType: String, usedOpenAI: Bool)
    case mileageUpdated(source: String)     // "mileage_sheet", "home_prompt", "service_plan", "edit_vehicle"
    case vehicleAdded(duringOnboarding: Bool)
    case documentAdded(category: String)
    case servicePlanViewed(hasSchedule: Bool)
    case paywallViewed(reason: String)      // "second_vehicle", "no_scans_left"

    var name: String {
        switch self {
        case .appLaunched:              return "App Launched"
        case .onboardingViewed:         return "Onboarding Viewed"
        case .signUpMethodSelected:     return "Sign Up Method Selected"
        case .emailSignUpStarted:       return "Email Sign Up Started"
        case .emailSignUpCompleted:     return "Email Sign Up Completed"
        case .emailSignUpFailed:        return "Email Sign Up Failed"
        case .logInCompleted:           return "Log In Completed"
        case .onboardingVehicleAdded:       return "Onboarding Vehicle Added"
        case .onboardingCompleted:          return "Onboarding Completed"
        case .lessonViewed:                 return "Lesson Viewed"
        case .lessonFigureInteracted:       return "Lesson Figure Interacted"
        case .wontStartGuideViewed:         return "Wont Start Guide Viewed"
        case .wontStartSymptomSelected:     return "Wont Start Symptom Selected"
        case .tabViewed:                    return "Tab Viewed"
        case .serviceLogged:                return "Service Logged"
        case .receiptScanStarted:           return "Receipt Scan Started"
        case .receiptScanCompleted:         return "Receipt Scan Completed"
        case .receiptScanFailed:            return "Receipt Scan Failed"
        case .mileageUpdated:               return "Mileage Updated"
        case .vehicleAdded:                 return "Vehicle Added"
        case .documentAdded:                return "Document Added"
        case .servicePlanViewed:            return "Service Plan Viewed"
        case .paywallViewed:                return "Paywall Viewed"
        }
    }

    var properties: [String: Any] {
        switch self {
        case .signUpMethodSelected(let method):
            return ["method": method]
        case .emailSignUpFailed(let reason):
            return ["reason": reason]
        case .logInCompleted(let method):
            return ["method": method]
        case .lessonViewed(let lessonId):
            return ["lesson_id": lessonId]
        case .lessonFigureInteracted(let lessonId, let figure):
            return ["lesson_id": lessonId, "figure": figure]
        case .wontStartSymptomSelected(let symptomId):
            return ["symptom_id": symptomId]
        case .tabViewed(let tab):
            return ["tab": tab]
        case .serviceLogged(let source, let serviceCount, let hasReceipt):
            return ["source": source, "service_count": serviceCount, "has_receipt": hasReceipt]
        case .receiptScanStarted(let fileType):
            return ["file_type": fileType]
        case .receiptScanCompleted(let fileType, let usedOpenAI), .receiptScanFailed(let fileType, let usedOpenAI):
            return ["file_type": fileType, "used_openai": usedOpenAI]
        case .mileageUpdated(let source):
            return ["source": source]
        case .vehicleAdded(let duringOnboarding):
            return ["during_onboarding": duringOnboarding]
        case .documentAdded(let category):
            return ["category": category]
        case .servicePlanViewed(let hasSchedule):
            return ["has_schedule": hasSchedule]
        case .paywallViewed(let reason):
            return ["reason": reason]
        default:
            return [:]
        }
    }
}

// MARK: - Analytics Service

final class AnalyticsService {
    static let shared = AnalyticsService()

    /// Turns events and Session Replay on or off together. When false, Amplitude never starts.
    private static let isEnabled = true

    private let amplitude: Amplitude?
    private let replay: AmplitudeSwiftSessionReplayPlugin?
    private var resumeReplayTask: Task<Void, Never>?

    private init() {
        guard Self.isEnabled, !PreviewSupport.isRunningForPreviews else {
            amplitude = nil
            replay = nil
            return
        }

        // Note: Configuration.autocapture has an internal setter in the current SDK; configuring it here causes "setter is inaccessible". We'll use the SDK defaults and Session Replay plugin.
        let config = Configuration(apiKey: "23322c9e2767bc2cfa022461c08d1e67")
        let amplitude = Amplitude(configuration: config)
        let replay = AmplitudeSwiftSessionReplayPlugin(sampleRate: 1.0)
        amplitude.add(plugin: replay)
        self.amplitude = amplitude
        self.replay = replay
        print("📊 [Analytics] Amplitude + Session Replay initialized")
    }

    func track(_ event: AnalyticsEvent) {
        let props = event.properties.isEmpty ? nil : event.properties
        amplitude?.track(eventType: event.name, eventProperties: props)
    }

    func identify(userId: String) {
        amplitude?.setUserId(userId: userId)
    }

    func reset() {
        amplitude?.reset()
    }

    // MARK: - Session Replay

    /// Stops recording while something private is on screen that can't be hidden on its own.
    func pauseReplay() {
        resumeReplayTask?.cancel()
        replay?.stop()
    }

    /// Waits for the private screen to finish closing before recording again.
    func resumeReplay() {
        resumeReplayTask?.cancel()
        resumeReplayTask = Task { [replay] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            replay?.start()
        }
    }
}
