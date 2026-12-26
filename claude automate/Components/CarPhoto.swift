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

/// A generic car that pulses, standing in for a picture that's being made.
struct CarPhotoPlaceholder: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bright = false

    var body: some View {
        Image("car-illustration")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .saturation(0)
            .opacity(bright ? 0.85 : 0.15)
            // Reduce Motion keeps the fade, so it still reads as loading, but nothing moves.
            .scaleEffect(reduceMotion ? 1 : bright ? 1.04 : 0.96)
            .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: bright)
            .onAppear { bright = true }
            .accessibilityLabel("Making a picture of your car")
    }
}
