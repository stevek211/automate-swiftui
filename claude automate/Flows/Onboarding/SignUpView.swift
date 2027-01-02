import SwiftUI

/// The screens that can be opened from Welcome.
enum AuthRoute: Hashable {
    case signUp
    case emailSignUp
    case logIn
    case forgotPassword(email: String)
    case checkEmail(email: String)
}

// MARK: - Create an account

/// Choose how to sign up: Apple, Google or email.
struct SignUpView: View {
    @Environment(AuthState.self) private var authState
    @Binding var path: [AuthRoute]
    let onSignedUp: () -> Void

    @State private var error = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Image("signup-driver")
                    .resizable()
                    .aspectRatio(362 / 185.339, contentMode: .fit)
                    .accessibilityHidden(true)
                    .padding(.horizontal, -18) // nearly edge to edge
                    .offset(x: -3)
                    .padding(.top, 31)

                Text("Create an account")
                    .font(.custom("Quicksand-SemiBold", size: 28))
                    .foregroundStyle(AuthColor.title)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 26)

                AuthBodyText("Keep your service history and reminders in one place.")
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 260)
                    .padding(.top, 10)

                VStack(spacing: 12) {
                    SocialSignInButtons(onSignedIn: onSignedUp) { error = $0 }
                    AuthPrimaryButton(title: "Sign up with email") {
                        AnalyticsService.shared.track(.signUpMethodSelected(method: "email"))
                        path.append(.emailSignUp)
                    }
                    if !error.isEmpty {
                        AuthErrorText(error).multilineTextAlignment(.center)
                    }
                }
                .padding(.top, 36)

                Button { path = [.logIn] } label: {
                    Text("Already have an account? \(Text("Log in").font(.custom("Quicksand-Bold", size: 15)).foregroundStyle(AuthColor.action))")
                        .font(.custom("Quicksand-Medium", size: 15))
                        .foregroundStyle(AuthColor.text)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.top, 18)

                VStack(spacing: 4) {
                    Text("By continuing, you agree to our")
                        .font(.custom("Quicksand-Medium", size: 13))
                        .foregroundStyle(AuthColor.text)
                    Text("Terms of Service and Privacy Policy")
                        .font(.custom("Quicksand-Bold", size: 13))
                        .foregroundStyle(AuthColor.action)
                }
                .padding(.top, 44)

                #if DEBUG
                Button("Dev Bypass (skip auth)") {
                    authState.devBypass()
                    onSignedUp()
                }
                .font(.custom("Quicksand-Medium", size: 12))
                .foregroundStyle(.orange)
                .padding(.top, 8)
                #endif
            }
            .padding(.horizontal, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.white.ignoresSafeArea())
        .toolbarBackground(.hidden, for: .navigationBar)
        .standardBackButton()
        .toolbar {
            ToolbarItem(placement: .principal) {
                ReevvvWordmark()
            }
        }
    }
}

// MARK: - Email sign-up

struct EmailSignUpView: View {
    @Environment(AuthState.self) private var authState
    @Binding var path: [AuthRoute]
    let onSignedUp: () -> Void

    @State private var firstName = ""
    @State private var email = ""
    @State private var password = ""
    @State private var nameError: String?
    @State private var emailError: String?
    @State private var passwordError: String?
    @State private var formError: String?
    @State private var isLoading = false
    @FocusState private var focusedField: AuthField?

    var body: some View {
        AuthFormScreen(focusedField: focusedField) {
            AuthHeader(title: "Create your account", subtitle: "Keep your service history and reminders in one place.")
                .padding(.bottom, 37)

            VStack(alignment: .leading, spacing: 23) {
                AuthTextField(label: "First name", text: $firstName, field: .firstName, focus: $focusedField,
                              error: nameError) { focusedField = .email }
                AuthTextField(label: "Email address", text: $email, field: .email, focus: $focusedField,
                              error: emailError) { focusedField = .password }
                AuthTextField(label: "Password", text: $password, field: .password, focus: $focusedField,
                              error: passwordError, submitLabel: .done, onSubmit: submit)
            }

            if passwordError == nil {
                Text("Use at least 8 characters.")
                    .font(.custom("Quicksand-Medium", size: 14))
                    .foregroundStyle(AuthColor.text)
                    .padding(.top, 8)
            }

            if let formError { AuthErrorText(formError).padding(.top, 16) }

            AuthPrimaryButton(title: "Create account", isLoading: isLoading, action: submit)
                .padding(.top, 46)

            AuthTextButton(title: "Already have an account? Log in") { path = [.logIn] }
                .padding(.top, 16)
        }
        .onAppear { AnalyticsService.shared.track(.emailSignUpStarted) }
        .onChange(of: firstName) { nameError = nil }
        .onChange(of: email) { emailError = nil }
        .onChange(of: password) { passwordError = nil }
    }

    private func submit() {
        guard !isLoading else { return }
        let name = firstName.trimmingCharacters(in: .whitespaces)
        formError = nil
        nameError = name.isEmpty ? "Enter your first name." : nil
        emailError = AuthValidation.isEmail(email) ? nil : AuthValidation.emailMessage
        passwordError = password.count < 8 ? "Use at least 8 characters." : nil
        guard nameError == nil, emailError == nil, passwordError == nil else { return }

        focusedField = nil
        isLoading = true
        Task {
            let result = await authState.signUp(name: name, email: email, password: password)
            isLoading = false
            if result.success {
                AnalyticsService.shared.track(.emailSignUpCompleted)
                onSignedUp()
            } else {
                let reason = result.error ?? "Something went wrong. Try again."
                AnalyticsService.shared.track(.emailSignUpFailed(reason: reason))
                formError = reason
            }
        }
    }
}

// MARK: - Log in

struct LogInView: View {
    @Environment(AuthState.self) private var authState
    @Binding var path: [AuthRoute]
    let onLoggedIn: () -> Void

    @State private var email = ""
    @State private var password = ""
    @State private var emailError: String?
    @State private var passwordError: String?
    @State private var formError: String?
    /// The last try failed, so the button says "Try again" until something is edited.
    @State private var didFail = false
    @State private var isLoading = false
    @FocusState private var focusedField: AuthField?

    var body: some View {
        AuthFormScreen(focusedField: focusedField) {
            AuthHeader(title: "Welcome back", subtitle: "Log in to open your garage.")
                .padding(.bottom, 43)

            VStack(alignment: .leading, spacing: 19) {
                AuthTextField(label: "Email address", text: $email, field: .email, focus: $focusedField,
                              error: emailError) { focusedField = .password }
                AuthTextField(label: "Password", text: $password, field: .password, focus: $focusedField,
                              error: passwordError, submitLabel: .go, onSubmit: submit)
            }

            if let formError { AuthErrorText(formError).padding(.top, 12) }

            AuthTextButton(title: "Forgot password?") {
                password = "" // or iOS offers to save the password that didn't work
                path.append(.forgotPassword(email: email.trimmingCharacters(in: .whitespaces)))
            }
            .padding(.top, 20)

            AuthPrimaryButton(title: didFail ? "Try again" : "Log in", isLoading: isLoading, action: submit)
                .padding(.top, 34)

            Text("or")
                .font(.custom("Quicksand-Medium", size: 14))
                .foregroundStyle(AuthColor.text)
                .frame(maxWidth: .infinity)
                .padding(.top, 13)
                .padding(.bottom, 16)

            SocialSignInButtons(onSignedIn: onLoggedIn) { formError = $0 }

            AuthTextButton(title: "New to Reevvv? Sign up") { path = [.signUp] }
                .padding(.top, 23)
        }
        .onChange(of: email) { clearErrors() }
        .onChange(of: password) { clearErrors() }
    }

    private func clearErrors() {
        emailError = nil
        passwordError = nil
        formError = nil
        didFail = false
    }

    private func submit() {
        guard !isLoading else { return }
        clearErrors()
        emailError = AuthValidation.isEmail(email) ? nil : AuthValidation.emailMessage
        passwordError = password.isEmpty ? "Enter your password." : nil
        guard emailError == nil, passwordError == nil else { return }

        focusedField = nil
        isLoading = true
        Task {
            let result = await authState.logIn(email: email, password: password)
            isLoading = false
            if result.success {
                onLoggedIn()
                return
            }
            didFail = true
            if result.error == AuthState.wrongLoginMessage {
                passwordError = result.error
            } else {
                formError = result.error ?? "Something went wrong. Try again."
            }
        }
    }
}

// MARK: - Forgot password

struct ForgotPasswordView: View {
    @Environment(AuthState.self) private var authState
    @Binding var path: [AuthRoute]

    @State private var email: String
    @State private var emailError: String?
    @State private var isLoading = false
    @FocusState private var focusedField: AuthField?

    init(email: String, path: Binding<[AuthRoute]>) {
        _email = State(initialValue: email)
        _path = path
    }

    var body: some View {
        AuthFormScreen(focusedField: focusedField) {
            AuthHeader(title: "Forgot your password?",
                       subtitle: "Enter the email you used for Reevvv and we’ll send you a reset link.")
                .padding(.bottom, 41)

            AuthTextField(label: "Email address", text: $email, field: .email, focus: $focusedField,
                          error: emailError, submitLabel: .send, onSubmit: submit)

            AuthPrimaryButton(title: "Send reset link", isLoading: isLoading, action: submit)
                .padding(.top, 48)

            AuthTextButton(title: "Back to log in") { path = [.logIn] }
                .padding(.top, 15)
        }
        .onChange(of: email) { emailError = nil }
    }

    private func submit() {
        guard !isLoading else { return }
        guard AuthValidation.isEmail(email) else {
            emailError = AuthValidation.emailMessage
            return
        }
        focusedField = nil
        isLoading = true
        Task {
            let result = await authState.resetPassword(email: email)
            isLoading = false
            if result.success {
                path.append(.checkEmail(email: email.trimmingCharacters(in: .whitespaces)))
            } else {
                emailError = result.error ?? "Something went wrong. Try again."
            }
        }
    }
}

// MARK: - Check your email

struct CheckYourEmailView: View {
    @Environment(AuthState.self) private var authState
    @Environment(\.dismiss) private var dismiss
    let email: String

    @State private var isResending = false
    @State private var didResend = false
    @State private var error: String?

    var body: some View {
        AuthFormScreen {
            AuthHeader(title: "Check your email",
                       subtitle: "If there’s an account for this email, we’ve sent a password reset link.")
                .padding(.bottom, 43)

            AuthNotice(text: email)

            AuthBodyText("Open the link in the email to choose a new password. Check your spam folder if you don’t see it.")
                .padding(.top, 33)

            AuthTextButton(title: isResending ? "Sending…" : "Resend email", action: resend)
                .disabled(isResending)
                .padding(.top, 51)

            AuthTextButton(title: "Use a different email") { dismiss() }
                .padding(.top, 8)

            if let error {
                AuthErrorText(error)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
            } else if didResend {
                AuthNotice(text: "Another reset link was requested.")
                    .padding(.top, 26)
            }
        }
    }

    private func resend() {
        error = nil
        didResend = false
        isResending = true
        Task {
            let result = await authState.resetPassword(email: email)
            isResending = false
            didResend = result.success
            if !result.success { error = result.error ?? "Something went wrong. Try again." }
        }
    }
}

// MARK: - Previews

#Preview("Create an account") {
    NavigationStack { SignUpView(path: .constant([.signUp]), onSignedUp: {}) }
        .environment(AuthState())
}

#Preview("Email sign-up") {
    NavigationStack { EmailSignUpView(path: .constant([.emailSignUp]), onSignedUp: {}) }
        .environment(AuthState())
}

#Preview("Log in") {
    NavigationStack { LogInView(path: .constant([.logIn]), onLoggedIn: {}) }
        .environment(AuthState())
}

#Preview("Forgot password") {
    NavigationStack { ForgotPasswordView(email: "", path: .constant([])) }
        .environment(AuthState())
}

#Preview("Check your email") {
    NavigationStack { CheckYourEmailView(email: "alex@example.com") }
        .environment(AuthState())
}
