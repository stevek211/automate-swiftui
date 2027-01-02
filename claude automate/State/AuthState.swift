import SwiftUI
import Supabase
import Auth
import AuthenticationServices

/// User model exposed to the rest of the app
struct LocalUser: Codable, Equatable {
    let id: UUID
    var name: String
    var email: String
    var authProvider: AuthProvider

    enum AuthProvider: String, Codable {
        case email
        case apple
        case google
    }

    init(id: UUID, name: String, email: String, authProvider: AuthProvider) {
        self.id = id
        self.name = name
        self.email = email
        self.authProvider = authProvider
    }

    init(from supabaseUser: User) {
        self.id = supabaseUser.id
        self.name = supabaseUser.userMetadata["full_name"]?.stringValue ?? "User"
        self.email = supabaseUser.email ?? ""

        let provider = supabaseUser.appMetadata["provider"]?.stringValue ?? "email"
        switch provider {
        case "apple": self.authProvider = .apple
        case "google": self.authProvider = .google
        default: self.authProvider = .email
        }
    }
}

@Observable
class AuthState {
    var currentUser: LocalUser? = nil
    var isLoading = true

    var isAuthenticated: Bool { currentUser != nil }

    private var authStateTask: Task<Void, Never>?
    private var appleSignInHelper: AppleSignInHelper?

    init() {
        if PreviewSupport.isRunningForPreviews {
            isLoading = false
            return
        }

        // Restore session synchronously is not possible; we'll rely on authStateChanges
        isLoading = true

        // Listen for auth state changes
        authStateTask = Task { [weak self] in
            for await (event, session) in SupabaseManager.client.auth.authStateChanges {
                guard let self else { return }
                await MainActor.run {
                    switch event {
                    case .signedIn:
                        if let session {
                            let user = LocalUser(from: session.user)
                            self.currentUser = user
                            let method = user.authProvider.rawValue
                            AnalyticsService.shared.identify(userId: user.id.uuidString)
                            AnalyticsService.shared.track(.logInCompleted(method: method))
                        }
                    // `.initialSession` is the login saved from last time, sent once at launch.
                    case .initialSession, .tokenRefreshed, .userUpdated:
                        if let session {
                            let user = LocalUser(from: session.user)
                            self.currentUser = user
                            AnalyticsService.shared.identify(userId: user.id.uuidString)
                        }
                    case .signedOut:
                        self.currentUser = nil
                        AnalyticsService.shared.reset()
                    default:
                        break
                    }
                    self.isLoading = false
                }
            }
        }
    }

    deinit {
        authStateTask?.cancel()
    }

    // MARK: - Dev Bypass

    /// Skip auth entirely for development — uses a fixed local user, no Supabase call.
    func devBypass() {
        let devUser = LocalUser(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            name: "Dev User",
            email: "dev@autoguard.test",
            authProvider: .email
        )
        currentUser = devUser
        isLoading = false
    }

    /// Mistakes people make while typing aren't ours to fix, so they aren't reported.
    private static func reportAccount(_ error: Error, _ name: String) {
        let typing = [
            "invalid_credentials", "user_already_exists", "email_exists", "weak_password", "email_not_confirmed",
            "email_address_invalid", "validation_failed", "same_password"
        ]
        if let error = error as? AuthError, typing.contains(error.errorCode.rawValue) { return }
        ErrorReporter.report(error, name, feature: .account)
    }

    /// Why signing up or in didn't work, for analytics. Never the message itself, which can repeat an email address.
    private static func reason(_ error: Error) -> String {
        if let error = error as? AuthError { return error.errorCode.rawValue }
        if AlertText.isExpected(error) { return "no connection or closed" }
        let plain = error as NSError
        return "\(plain.domain) \(plain.code)"
    }

    // MARK: - Sign Up

    func signUp(name: String, email: String, password: String) async -> (success: Bool, error: String?) {
        let normalizedEmail = email.lowercased().trimmingCharacters(in: .whitespaces)
        let trimmedName = name.trimmingCharacters(in: .whitespaces)

        guard !trimmedName.isEmpty else {
            return (false, "Please enter your name")
        }
        guard !normalizedEmail.isEmpty else {
            return (false, "Please enter your email")
        }
        guard password.count >= 8 else {
            return (false, "Password must be at least 8 characters")
        }

        do {
            try await SupabaseManager.client.auth.signUp(
                email: normalizedEmail,
                password: password,
                data: ["full_name": .string(trimmedName)]
            )
            return (true, nil)
        } catch {
            Self.reportAccount(error, "Signing up with email failed")
            AnalyticsService.shared.track(.emailSignUpFailed(reason: Self.reason(error)))
            return (false, error.localizedDescription)
        }
    }

    // MARK: - Log In

    static let wrongLoginMessage = "Email or password is incorrect. Try again."

    func logIn(email: String, password: String) async -> (success: Bool, error: String?) {
        let normalizedEmail = email.lowercased().trimmingCharacters(in: .whitespaces)

        guard !normalizedEmail.isEmpty else {
            return (false, "Please enter your email")
        }
        guard !password.isEmpty else {
            return (false, "Please enter your password")
        }

        do {
            try await SupabaseManager.client.auth.signIn(
                email: normalizedEmail,
                password: password
            )
            return (true, nil)
        } catch let error as AuthError where error.errorCode == .invalidCredentials {
            AnalyticsService.shared.track(.logInFailed(method: "email", reason: Self.reason(error)))
            return (false, Self.wrongLoginMessage)
        } catch {
            Self.reportAccount(error, "Logging in with email failed")
            AnalyticsService.shared.track(.logInFailed(method: "email", reason: Self.reason(error)))
            return (false, error.localizedDescription)
        }
    }

    // MARK: - Apple Sign In

    func signInWithApple() async -> (success: Bool, error: String?) {
        do {
            let helper = AppleSignInHelper()
            self.appleSignInHelper = helper // retain during async operation
            let result = try await helper.performSignIn()
            self.appleSignInHelper = nil

            try await SupabaseManager.client.auth.signInWithIdToken(
                credentials: .init(
                    provider: .apple,
                    idToken: result.idToken,
                    nonce: result.nonce
                )
            )

            // Update name if Apple provided it (only on first sign-in)
            if let fullName = result.fullName {
                let name = [fullName.givenName, fullName.familyName]
                    .compactMap { $0 }
                    .joined(separator: " ")
                if !name.isEmpty {
                    _ = try? await SupabaseManager.client.auth.update(
                        user: UserAttributes(data: ["full_name": .string(name)])
                    )
                }
            }

            return (true, nil)
        } catch {
            self.appleSignInHelper = nil
            AnalyticsService.shared.track(.logInFailed(method: "apple", reason: Self.reason(error)))
            if (error as NSError).code == ASAuthorizationError.canceled.rawValue {
                return (false, nil) // user cancelled, no error message
            }
            Self.reportAccount(error, "Signing in with Apple failed")
            return (false, error.localizedDescription)
        }
    }

    // MARK: - Google Sign In

    func signInWithGoogle() async -> (success: Bool, error: String?) {
        do {
            try await SupabaseManager.client.auth.signInWithOAuth(
                provider: .google,
                redirectTo: URL(string: "com.automate.app://auth-callback")
            )
            return (true, nil)
        } catch {
            Self.reportAccount(error, "Signing in with Google failed")
            AnalyticsService.shared.track(.logInFailed(method: "google", reason: Self.reason(error)))
            return (false, error.localizedDescription)
        }
    }

    // MARK: - Reset Password

    func resetPassword(email: String) async -> (success: Bool, error: String?) {
        let normalized = email.lowercased().trimmingCharacters(in: .whitespaces)
        guard !normalized.isEmpty else {
            return (false, "Please enter your email")
        }
        do {
            try await SupabaseManager.client.auth.resetPasswordForEmail(normalized)
            return (true, nil)
        } catch {
            Self.reportAccount(error, "Sending a password reset failed")
            return (false, error.localizedDescription)
        }
    }

    // MARK: - Log Out

    func logOut() async {
        try? await SupabaseManager.client.auth.signOut()
        currentUser = nil
    }

    // MARK: - Delete Account

    /// Deletes the account and its data on the server, then what this phone saved, then signs out.
    /// If the server doesn't confirm, the phone's data and the login stay, so the user can try again.
    @MainActor
    func deleteAccount(appState: AppState) async -> (success: Bool, error: String?) {
        guard let userId = currentUser?.id else { return (false, "You're not signed in.") }
        do {
            try await EdgeFunctions.deleteAccount()
        } catch {
            print("🗑️ [DeleteAccount] \(error)")
            ErrorReporter.report(error, "An account couldn't be deleted", feature: .account)
            return (false, "Your account wasn't deleted. Check your connection and try again.")
        }
        AnalyticsService.shared.track(.accountDeleted)
        // Clear memory first, so nothing still running can save the files again.
        appState.clear()
        AppState.deleteLocalData(for: userId)
        await logOut()
        return (true, nil)
    }

    // MARK: - Update Profile

    func updateName(_ newName: String) async {
        do {
            try await SupabaseManager.client.auth.update(
                user: UserAttributes(data: ["full_name": .string(newName)])
            )
            if var user = currentUser {
                user.name = newName
                currentUser = user
            }
        } catch {
            // Non-critical, so the person isn't told.
            Self.reportAccount(error, "A name couldn't be changed")
        }
    }
}
