import AmplitudeSessionReplay
import QuickLook
import SwiftUI

extension View {
    /// Keeps a view that can show someone's documents out of Session Replay recordings.
    func hiddenFromReplay() -> some View {
        amp_setBlocked(true)
    }

    /// `quickLookPreview` for saved documents. The system draws that screen, so it can't be marked as
    /// hidden; recording pauses while it's open instead.
    func privateQuickLookPreview(_ url: Binding<URL?>) -> some View {
        quickLookPreview(url)
            .onChange(of: url.wrappedValue != nil) { _, isOpen in
                if isOpen {
                    AnalyticsService.shared.pauseReplay()
                } else {
                    AnalyticsService.shared.resumeReplay()
                }
            }
    }
}
