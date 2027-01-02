import SwiftUI

extension View {
    /// Sends the event the first time this view appears. Coming back to it from the next screen doesn't count again.
    func tracksView(_ event: AnalyticsEvent) -> some View { modifier(TracksView(event: event)) }

    func tracksScreen(_ name: String) -> some View { tracksView(.screenViewed(name)) }
}

private struct TracksView: ViewModifier {
    let event: AnalyticsEvent
    @State private var isTracked = false

    func body(content: Content) -> some View {
        content.onAppear {
            guard !isTracked else { return }
            isTracked = true
            AnalyticsService.shared.track(event)
        }
    }
}
