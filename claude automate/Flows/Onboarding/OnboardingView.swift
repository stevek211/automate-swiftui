import Supabase
import SwiftUI

struct OnboardingView: View {
    @Environment(AuthState.self) private var authState
    @Environment(AppState.self) private var appState
    let onSplashFinished: () -> Void
    let onComplete: () -> Void

    /// - Parameters:
    ///   - showsSplash: Plays the logo first. Only for opening the app, not for logging in or out.
    ///   - isSignedIn: Skips the login screens and starts at adding a car.
    ///   - onSplashFinished: The logo has played, so the next onboarding screen can skip it.
    init(showsSplash: Bool = true, isSignedIn: Bool = false,
         onSplashFinished: @escaping () -> Void = {}, onComplete: @escaping () -> Void) {
        self.onSplashFinished = onSplashFinished
        self.onComplete = onComplete
        _showGarageIntro = State(initialValue: isSignedIn)
        _showSplash = State(initialValue: showsSplash)
    }

    @State private var showAddVehicle = false
    @State private var showGarageIntro: Bool
    @State private var authPath: [AuthRoute] = []
    @State private var showSplash: Bool
    @State private var splashOpacity: Double = 1.0
    @State private var logoScale: Double = 0.7
    @State private var logoOpacity: Double = 0.0

    var body: some View {
        ZStack {
            if showSplash {
                splashScreen
                    .opacity(splashOpacity)
                    .onAppear {
                        // Pop the logo in
                        withAnimation(.spring(duration: 0.5, bounce: 0.3)) {
                            logoScale = 1.0
                            logoOpacity = 1.0
                        }
                        // Then fade out after a pause
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                            withAnimation(.easeInOut(duration: 0.5)) {
                                splashOpacity = 0
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                                showSplash = false
                                onSplashFinished()
                            }
                        }
                    }
            } else if showAddVehicle {
                OnboardingAddVehicleView {
                    AnalyticsService.shared.track(.onboardingCompleted)
                    onComplete()
                }
                .transition(.move(edge: .trailing))
            } else if showGarageIntro {
                OnboardingGarageIntroView {
                    withAnimation { showAddVehicle = true }
                }
                .transition(.move(edge: .trailing))
            } else {
                authPage
                    .transition(.move(edge: .leading))
                    .onAppear {
                        AnalyticsService.shared.track(.onboardingViewed)
                    }
            }
        }
        .animation(.easeInOut(duration: 0.35), value: showAddVehicle)
    }

    // MARK: - Splash Screen

    private var splashScreen: some View {
        LinearGradient(
            stops: [
                Gradient.Stop(color: Color.theme.background, location: 0.00),
                Gradient.Stop(color: Color.theme.surfaceAlt, location: 1.00),
            ],
            startPoint: UnitPoint(x: 0.5, y: 0),
            endPoint: UnitPoint(x: 0.5, y: 1)
        )
        .ignoresSafeArea()
            .overlay(
                Image("reevvv-wordmark")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 280)
                    .accessibilityLabel("Reevvv")
                    .scaleEffect(logoScale)
                    .opacity(logoOpacity)
            )
    }

    // MARK: - Welcome

    private var authPage: some View {
        NavigationStack(path: $authPath) {
            welcomeView
                .navigationDestination(for: AuthRoute.self) { route in
                    Group {
                        switch route {
                        case .signUp: SignUpView(path: $authPath, onSignedUp: finishSignIn).tracksScreen("Sign Up")
                        case .emailSignUp: EmailSignUpView(path: $authPath, onSignedUp: finishSignIn)
                        case .logIn: LogInView(path: $authPath, onLoggedIn: finishSignIn).tracksScreen("Log In")
                        case .forgotPassword(let email): ForgotPasswordView(email: email, path: $authPath).tracksScreen("Forgot Password")
                        case .checkEmail(let email): CheckYourEmailView(email: email)
                        }
                    }
                    .environment(authState)
                }
        }
    }

    private func finishSignIn() {
        // RootView takes over once the account loads: Home if it has cars, otherwise the
        // new-user intro. Stay on this screen until then instead of flashing the intro.
        // The login can finish before `authState` hears about it.
        if authState.currentUser != nil || SupabaseManager.client.auth.currentUser != nil { return }
        authPath = []
        withAnimation { showGarageIntro = true }
    }

    private var welcomeView: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                illustrations
                    .offset(y: 5)
                    .frame(width: Self.collageSize.width, height: Self.collageSize.height)
                    .scaleEffect(min(geo.size.width / Self.collageSize.width, geo.size.height / Self.collageSize.height))
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            .accessibilityHidden(true)

            VStack(spacing: 0) {
                ReevvvWordmark()

                Text("Know your car.")
                    .font(.custom("Quicksand-Medium", size: 17))
                    .foregroundStyle(AuthColor.text)
                    .padding(.top, 6)

                VStack(spacing: 12) {
                    AuthPrimaryButton(title: "Create an account") { authPath = [.signUp] }
                        .compositingGroup() // so the shadow falls from the button, not its text
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 4)
                    AuthOutlineButton(title: "Log in", titleColor: AuthColor.action, borderColor: Color(hex: "3C3C43").opacity(0.29)) {
                        authPath = [.logIn]
                    }
                }
                .padding(.top, 32)

                Text("By signing up, you agree to our Terms and Privacy Policy.")
                    .font(.custom("Quicksand-SemiBold", size: 12))
                    .foregroundStyle(AuthColor.text)
                    .multilineTextAlignment(.center)
                    .padding(.top, 13)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 5)
        }
        .background(Color.white.ignoresSafeArea())
    }

    private static let collageSize = CGSize(width: 402, height: 470)

    /// Twelve car parts, laid out around the center of `collageSize` and scaled to fit the screen.
    private var illustrations: some View {
        ZStack {
            // Row 1
            Image("engine-block")
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 110, height: 110)
                .rotationEffect(.degrees(-8))
                .offset(x: -120, y: -170)

            Image("car-hood")
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 110, height: 110)
                .rotationEffect(.degrees(5))
                .offset(x: 0, y: -170)

            Image("brake-caliper")
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 100, height: 100)
                .rotationEffect(.degrees(10))
                .offset(x: 120, y: -170)

            // Row 2
            Image("speedometer")
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 105, height: 105)
                .rotationEffect(.degrees(-6))
                .offset(x: -120, y: -50)

            Image("service-invoice")
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 120, height: 120)
                .rotationEffect(.degrees(4))
                .offset(x: 0, y: -50)

            Image("wrench")
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 105, height: 105)
                .rotationEffect(.degrees(-10))
                .offset(x: 120, y: -50)

            // Row 3
            Image("car-battery")
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 100, height: 100)
                .rotationEffect(.degrees(7))
                .offset(x: -110, y: 60)

            Image("license-plate")
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 105, height: 105)
                .rotationEffect(.degrees(-5))
                .offset(x: 10, y: 60)

            Image("jack-stand")
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 100, height: 100)
                .rotationEffect(.degrees(8))
                .offset(x: 120, y: 60)

            // Row 4
            Image("car-lift")
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 100, height: 100)
                .rotationEffect(.degrees(-6))
                .offset(x: -120, y: 165)

            Image("fuel-nozzle")
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 100, height: 100)
                .rotationEffect(.degrees(-7))
                .offset(x: 0, y: 170)

            Image("tool-box")
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 100, height: 100)
                .rotationEffect(.degrees(8))
                .offset(x: 120, y: 165)
        }
    }
}

#Preview {
    OnboardingView(onComplete: {})
        .environment(AuthState())
        .environment(AppState())
}
