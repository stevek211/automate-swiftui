import Foundation
import Sentry

/// Tells us when something goes wrong, crashes included. Sentry emails once per problem: when it's new, when it comes back
/// after being resolved, or when it spikes. The server functions and the car lookup service report their own.
///
/// Nothing personal is sent: no names, emails, VINs, receipts, document titles or screenshots. A car's year, make and model are fine.
nonisolated enum ErrorReporter {

    enum Feature: String {
        case schedule, receipts, documents, savedData = "saved data", cars, account, carLists = "car lists", carPictures = "car pictures"
    }

    /// From Sentry → Settings → Client Keys (DSN). Public: it can only send problems, not read them. Empty keeps reporting off.
    private static let dsn = "https://8ca2457d3c44041b3c8b93e9edd40a9f@o4512705884782592.ingest.us.sentry.io/4512705887207424"

    private static var isOn: Bool { SentrySDK.isEnabled }

    static func start() {
        let arguments = ProcessInfo.processInfo.arguments
        guard !dsn.isEmpty, !PreviewSupport.isRunningForPreviews, !arguments.contains("-demoHome") else { return }
        SentrySDK.start { options in
            options.dsn = dsn
            #if DEBUG
            options.environment = "development"
            #else
            options.environment = "production"
            #endif
            options.sendDefaultPii = false
            options.attachScreenshot = false
            options.attachViewHierarchy = false
            // These would record what was tapped and every web address, which can hold a VIN.
            options.enableSwizzling = false
            options.enableAutoBreadcrumbTracking = false
            options.enableNetworkBreadcrumbs = false
            options.enableNetworkTracking = false
            options.enableCaptureFailedRequests = false
            options.beforeSend = { event in
                event.exceptions?.forEach { $0.value = $0.value.map(AlertText.scrub) }
                return event
            }
        }
        #if DEBUG
        // `-testAlert` and `-testCrash`: check that alerts arrive. A crash is sent the next time the app opens.
        if arguments.contains("-testAlert") { problem("Test alert from the app", feature: .schedule) }
        if arguments.contains("-testCrash") { SentrySDK.crash() }
        #endif
    }

    /// An error was thrown. `name` says what the person was left without, and groups the alert.
    static func report(_ error: Error, _ name: String, feature: Feature, details: [String: String] = [:]) {
        guard !AlertText.isExpected(error) else { return }
        problem(name, feature: feature, details: details.merging(["error": AlertText.describe(error)]) { mine, _ in mine })
    }

    /// Something went wrong without an error.
    /// - Parameters:
    ///   - per: a new alert for each of these, such as each car.
    ///   - daily: a new alert each day, for limits that reset overnight.
    static func problem(
        _ name: String, feature: Feature, details: [String: String] = [:], per: String? = nil, daily: Bool = false, isWarning: Bool = false
    ) {
        guard isOn else { return }
        var group = [feature.rawValue, name]
        if let per { group.append(per) }
        if daily { group.append(Date.now.formatted(.iso8601.year().month().day())) }
        guard AlertText.isFirst(group.joined(separator: "|")) else { return }

        let event = Event(level: isWarning ? .warning : .error)
        event.message = SentryMessage(formatted: per.map { "\(name): \($0)" } ?? name)
        event.fingerprint = group
        event.tags = ["feature": feature.rawValue]
        event.context = ["details": details.mapValues(AlertText.scrub)]
        SentrySDK.capture(event: event)
    }
}
