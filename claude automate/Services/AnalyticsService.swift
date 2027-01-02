import AmplitudeSwift
import Foundation

/// Sends the app's own events (AnalyticsEvent) to Amplitude. Nothing is recorded from the screen.
/// Off in debug builds, so our own testing doesn't mix with real use: add the launch argument `-testAnalytics` to send from one.
final class AnalyticsService {
    static let shared = AnalyticsService()

    /// The one switch. When false, Amplitude isn't started at all.
    private static let isEnabled = true

    /// True in demo mode, where the cars aren't anyone's.
    var isPaused = false

    private let amplitude: Amplitude?

    private init() {
        #if DEBUG
        let isWanted = ProcessInfo.processInfo.arguments.contains("-testAnalytics")
        #else
        let isWanted = true
        #endif
        guard Self.isEnabled, isWanted, !PreviewSupport.isRunningForPreviews else {
            amplitude = nil
            return
        }
        amplitude = Amplitude(configuration: Configuration(
            apiKey: "23322c9e2767bc2cfa022461c08d1e67",
            // Earlier builds saved Apple's device id under the default name. A new one starts with a random id.
            instanceName: "events",
            // No location, and no id that other apps could share.
            trackingOptions: TrackingOptions()
                .disableTrackIpAddress().disableTrackCountry().disableTrackRegion().disableTrackCity().disableTrackDMA()
                .disableTrackIDFV().disableTrackCarrier(),
            autocapture: .sessions,
            migrateLegacyData: false,
            // Or Amplitude's website could turn on recording of taps, screens and web addresses.
            enableAutoCaptureRemoteConfig: false,
            enableDiagnostics: false
        ))
    }

    func track(_ event: AnalyticsEvent) {
        guard let amplitude, !isPaused else { return }
        let (name, properties) = event.payload
        amplitude.track(eventType: name, eventProperties: properties.isEmpty ? nil : properties)
    }

    /// `userId` is the account's random id, never an email.
    func identify(userId: String) { amplitude?.setUserId(userId: userId) }

    func reset() { amplitude?.reset() }
}
