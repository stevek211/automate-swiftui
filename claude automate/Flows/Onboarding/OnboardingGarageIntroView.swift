import SwiftUI

struct OnboardingGarageIntroView: View {
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Fills the width and trims the picture's empty sides.
            Color.clear
                .aspectRatio(402 / 340.68, contentMode: .fit)
                .overlay {
                    Image(uiImage: .garageIntroIllustration)
                        .resizable()
                        .renderingMode(.original)
                        .scaledToFill()
                }
                .clipped()
                .accessibilityHidden(true)
                .padding(.top, 34)

            VStack(spacing: 0) {
                Text("YOUR GARAGE")
                    .font(.custom("Quicksand-Bold", size: 12))
                    .tracking(1.6)
                    .foregroundStyle(AuthColor.action)

                Text("Let’s meet your car")
                    .font(.custom("Quicksand-SemiBold", size: 29))
                    .foregroundStyle(AuthColor.title)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 20)

                Text("Tell us a little about your car so we can build your service plan.")
                    .font(.custom("Quicksand-Medium", size: 17))
                    .foregroundStyle(AuthColor.text)
                    .padding(.top, 20)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 22)
            .padding(.top, 22)

            Spacer(minLength: 24)

            AuthPrimaryButton(title: "Add my car", action: onContinue)
                .padding(.horizontal, 20)
                .padding(.bottom, 26)
        }
        .background(Color.white.ignoresSafeArea())
    }
}

#Preview {
    OnboardingGarageIntroView(onContinue: {})
        .environment(AppState())
        .environment(AuthState())
}
