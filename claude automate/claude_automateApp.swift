import SwiftUI
import Supabase
import CoreText
import UserNotifications

@main
struct AutoGuardApp: App {
    @State private var appState = AppState()
    @State private var authState = AuthState()

    init() {
        ErrorReporter.start() // first, so it catches anything after it
        registerBundleFonts()
        applyNavigationBarFonts()
        // Route taps on "update your odometer" reminders back into the app.
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        guard !PreviewSupport.isRunningForPreviews else { return }
        AnalyticsService.shared.track(.appLaunched)
    }

    private func registerBundleFonts() {
        let fontNames = [
            "Poppins-Light", "Poppins-Regular", "Poppins-Medium", "Poppins-SemiBold", "Poppins-Bold",
            "Quicksand-Light", "Quicksand-Regular", "Quicksand-Medium", "Quicksand-SemiBold", "Quicksand-Bold",
            "Roboto-Regular", "AnonymousPro-Regular", "AnonymousPro-Bold", "Audiowide-Regular",
            "IBMPlexMono-Medium", "IBMPlexMono-SemiBold",
        ]
        for name in fontNames {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    /// System navigation bar titles and bar buttons ("Done") are drawn by UIKit and ignore
    /// SwiftUI `.font`, so set Quicksand on them here. Only the text attributes are touched,
    /// so the bars keep their default (Liquid Glass) backgrounds.
    private func applyNavigationBarFonts() {
        func quicksand(_ name: String, _ size: CGFloat, _ style: UIFont.TextStyle) -> UIFont {
            let base = UIFont(name: name, size: size) ?? .systemFont(ofSize: size)
            return UIFontMetrics(forTextStyle: style).scaledFont(for: base)
        }
        let bar = UINavigationBar.appearance()
        bar.titleTextAttributes = [.font: quicksand("Quicksand-SemiBold", 17, .headline)]
        bar.largeTitleTextAttributes = [.font: quicksand("Quicksand-Bold", 34, .largeTitle)]
        UIBarButtonItem.appearance().setTitleTextAttributes(
            [.font: quicksand("Quicksand-SemiBold", 17, .body)], for: .normal)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
                .environment(authState)
                .onOpenURL { url in
                    Task {
                        do {
                            try await SupabaseManager.client.auth.session(from: url)
                        } catch {
                            ErrorReporter.report(error, "Opening the app from a sign-in link failed", feature: .account)
                        }
                    }
                }
        }
    }
}

struct RootView: View {
    @Environment(AuthState.self) private var authState
    @Environment(AppState.self) private var appState

    @State private var showOnboarding: Bool? = nil
    /// The logo splash is for opening the app, so it doesn't play again after signing up, logging in or logging out.
    @State private var showsSplash = true
    /// We couldn't ask the server whether this account has cars. Without an answer, don't treat them as new.
    @State private var carCheckFailed = false

    var body: some View {
        Group {
            if carCheckFailed {
                carCheckFailedView
            } else if authState.isLoading || showOnboarding == nil {
                ZStack {
                    Color.agBackground.ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView()
                            .controlSize(.large)
                        Text("Loading...")
                            .font(.quicksandScaled(.medium, size: 14))
                            .foregroundStyle(Color.agMutedForeground)
                    }
                }
            } else if showOnboarding == true {
                OnboardingView(showsSplash: showsSplash, isSignedIn: authState.currentUser != nil,
                               onSplashFinished: { showsSplash = false }) {
                    withAnimation {
                        showOnboarding = false
                        appState.hasCompletedOnboarding = true
                    }
                }
                .id(authState.currentUser?.id) // start over at the right screen when someone signs in or out
            } else {
                ContentView()
                    // Rebuild the screens when the palette changes, in case a view cached a color.
                    .id(ThemeStore.shared.palette.id)
            }
        }
        .onAppear {
            #if DEBUG
            // `-demoHome` launch argument: skip auth and land on Home with demo data (UI checks only).
            if ProcessInfo.processInfo.arguments.contains("-demoHome") {
                appState.isDemo = true
                appState.selectedVehicleId = appState.vehicles.first?.id
                showOnboarding = false
                // `-scanReceipt <path>`: go straight to scanning that photo or PDF (see QuickLogView).
                appState.showQuickLog = ProcessInfo.processInfo.arguments.contains("-scanReceipt")
                return
            }
            // `-showOnboarding`: open the onboarding/auth screens even when signed in (UI checks only).
            if ProcessInfo.processInfo.arguments.contains("-showOnboarding") {
                showOnboarding = true
                return
            }
            // `-debugUser <uuid>`: open that account's locally saved data without signing in
            // (UI checks against real saved cars; nothing is sent to the server).
            let args = ProcessInfo.processInfo.arguments
            if let index = args.firstIndex(of: "-debugUser"), index + 1 < args.count,
               let userId = UUID(uuidString: args[index + 1]) {
                appState.configure(for: userId)
                showOnboarding = false
                if args.contains("-refreshSchedule"), let id = appState.selectedVehicleId ?? appState.vehicles.first?.id {
                    Task { await appState.debugRefreshSchedule(for: id) }
                }
                return
            }
            #endif
            // On launch: if already authenticated, configure AppState for that user
            if let user = authState.currentUser {
                appState.configure(for: user.id)
                openAccount(user.id)
            } else {
                showOnboarding = true
            }
        }
        .onChange(of: authState.currentUser) { oldUser, newUser in
            if let user = newUser {
                // Login or signup — load this user's scoped data
                appState.configure(for: user.id)
                // The same person mid-setup (their name just arrived, say) stays where they are.
                if oldUser?.id != user.id || appState.hasCompletedOnboarding { openAccount(user.id) }
            } else {
                // Logout — clear all in-memory user data
                appState.clear()
                carCheckFailed = false
                showsSplash = false
                withAnimation {
                    showOnboarding = true
                }
            }
        }
        // Tapped an "update your odometer" reminder: open that car's mileage sheet on Home.
        .onChange(of: NotificationRouter.shared.pendingMileageVehicleId) { _, _ in
            openPendingMileagePrompt()
        }
        .onChange(of: showOnboarding) { _, _ in
            openPendingMileagePrompt() // cold launch from a notification tap
        }
    }

    /// Home for an account that has finished setup or has cars saved, otherwise setup.
    private func openAccount(_ userId: UUID) {
        carCheckFailed = false
        guard !appState.hasCompletedOnboarding else {
            showOnboarding = false
            return
        }
        showOnboarding = nil // "Loading..." while we ask
        Task {
            do {
                let hasCars = try await appState.restoreCars(for: userId)
                guard authState.currentUser?.id == userId else { return }
                showOnboarding = !hasCars
            } catch {
                guard authState.currentUser?.id == userId else { return }
                print("🚗 [Restore] Couldn't load the account's cars: \(error)")
                ErrorReporter.report(error, "Someone's cars couldn't be loaded after signing in", feature: .cars)
                carCheckFailed = true
            }
        }
    }

    private var carCheckFailedView: some View {
        ZStack {
            Color.agBackground.ignoresSafeArea()
            VStack(spacing: 12) {
                Text("We couldn’t load your cars")
                    .font(.quicksandScaled(.bold, size: 22))
                    .foregroundStyle(Color.agForeground)
                Text("Check your connection and try again.")
                    .font(.quicksandScaled(.medium, size: 15))
                    .foregroundStyle(Color.agMutedForeground)
                Button {
                    if let user = authState.currentUser { openAccount(user.id) }
                } label: {
                    Text("Try again")
                        .font(.quicksandScaled(.bold, size: 17))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Color.theme.secondary, in: .rect(cornerRadius: 16))
                }
                .buttonStyle(ScaleButtonStyle())
                .padding(.top, 12)
                Button("Log out") { Task { await authState.logOut() } }
                    .font(.quicksandScaled(.semibold, size: 15))
                    .foregroundStyle(Color.agPrimary)
                    .frame(minHeight: 44)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 22)
        }
    }

    private func openPendingMileagePrompt() {
        guard showOnboarding == false,
              let id = NotificationRouter.shared.pendingMileageVehicleId,
              appState.vehicles.contains(where: { $0.id == id })
        else { return }
        NotificationRouter.shared.pendingMileageVehicleId = nil
        AnalyticsService.shared.track(.reminderOpened)
        appState.selectedVehicleId = id
        appState.selectedTab = .home
        appState.showMileageUpdater = true
    }
}
