import SwiftUI

/// A side view of someone's car, from `CarImageStore`. Shows a faint generic car while a new picture is
/// being made, fades the picture in when it's done, and shows `fallback` if there won't be one.
struct CarPhoto<Fallback: View>: View {
    let vehicle: Vehicle
    /// Pictures face right. Mirroring gives a left-facing car without making (and paying for) a second one.
    var facesLeft = false
    @ViewBuilder var fallback: Fallback

    @Environment(AppState.self) private var appState: AppState?

    /// Every picture is this shape, with the car 90% of the width and its tires at the same height.
    static var aspect: CGFloat { 2 }

    var body: some View {
        ZStack {
            // The demo has no account to ask with.
            if appState?.isDemo == true {
                fallback
            } else {
                switch CarImageStore.shared.phase(for: vehicle) {
                case .unknown:
                    Color.clear
                case .making:
                    CarPhotoPlaceholder()
                        .transition(.opacity)
                case .ready(let image):
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .scaleEffect(x: facesLeft ? -1 : 1)
                        .transition(.opacity)
                case .unavailable:
                    fallback
                        .transition(.opacity)
                }
            }
        }
        .task(id: vehicle) {
            if appState?.isDemo != true { CarImageStore.shared.load(vehicle) }
        }
    }
}

/// A generic car that gently breathes, standing in for a picture that's being made.
struct CarPhotoPlaceholder: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        Image("car-illustration")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .saturation(0)
            .opacity(dim ? 0.18 : 0.35)
            .animation(reduceMotion ? nil : .easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: dim)
            .onAppear { dim = !reduceMotion }
            .accessibilityLabel("Making a picture of your car")
    }
}
