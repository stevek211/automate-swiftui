import SwiftUI

/// A picture of someone's car, from `CarImageStore`. Shows a faint generic car while a new picture is
/// being made, fades the picture in when it's done, and shows `fallback` if there won't be one.
struct CarPhoto<Fallback: View>: View {
    let vehicle: Vehicle
    var angle = CarAngle.front
    @ViewBuilder var fallback: Fallback

    @Environment(AppState.self) private var appState: AppState?

    /// The shape of the `.front` picture, with the car 90% of the width and its lowest tire at the same height.
    static var aspect: CGFloat { 2 }

    var body: some View {
        ZStack {
            // The demo has no account to ask with.
            if appState?.isDemo == true {
                fallback
            } else {
                switch CarImageStore.shared.phase(for: vehicle, angle) {
                case .unknown:
                    Color.clear
                case .making:
                    CarPhotoPlaceholder()
                        // Where the car will stand: the square picture has its clear space above it.
                        .frame(maxHeight: .infinity, alignment: angle == .illustration ? .bottom : .center)
                        .offset(y: angle == .illustration ? 30 : 0) // the sketch has clear space below its wheels
                        .transition(.opacity)
                case .ready(let image):
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .transition(.opacity)
                case .unavailable:
                    fallback
                        .transition(.opacity)
                }
            }
        }
        .task(id: vehicle) {
            if appState?.isDemo != true { CarImageStore.shared.load(vehicle, angle) }
        }
    }
}

/// A generic car that pulses in place, standing in for a picture that's being made.
///
/// The pulse comes from the clock rather than a repeating animation. A repeating animation also picks up
/// any change of size or position while the screen settles, and then replays that move forever.
struct CarPhotoPlaceholder: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now

    /// Seconds from faint to bright and back.
    private static let period = 1.6

    var body: some View {
        TimelineView(.animation) { timeline in
            // 0 (faint) to 1 (bright), easing at both ends.
            let bright = (1 - cos(timeline.date.timeIntervalSince(start) / Self.period * 2 * .pi)) / 2
            Image("car-illustration")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .saturation(0)
                .opacity(0.15 + 0.7 * bright)
                // Reduce Motion keeps the fade, so it still reads as loading, but nothing moves.
                .scaleEffect(reduceMotion ? 1 : 0.96 + 0.08 * bright)
        }
        .accessibilityLabel("Making a picture of your car")
    }
}
