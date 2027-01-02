import SwiftUI

// Shared pieces of the welcome, sign-up and login screens (Figma 47UseyOSlCdgq1AlgmsSXS, 6:2).

// MARK: - Colors

enum AuthColor {
    static var action: Color { Color.theme.brandDeep }
    static let title = Color(hex: "203431")
    static let text = Color(hex: "576762")
    static let border = Color(hex: "DADDD7")
    static let error = Color(hex: "A13D2E")
    static let noticeFill = Color(hex: "E4EEE8")
}

// MARK: - Buttons

/// The green button for a screen's main action.
struct AuthPrimaryButton: View {
    let title: String
    var isLoading = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.custom("Quicksand-SemiBold", size: 17))
                .opacity(isLoading ? 0 : 1)
                .overlay { if isLoading { ProgressView().tint(.white) } }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(AuthColor.action, in: .rect(cornerRadius: 16))
        }
        .buttonStyle(OnboardingScaleStylePublic())
        .disabled(isLoading)
        .accessibilityLabel(title)
    }
}

/// A white outlined button, with an optional logo at its leading edge.
struct AuthOutlineButton: View {
    let title: String
    var icon: String? = nil
    var titleColor = AuthColor.title
    var borderColor = AuthColor.border
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.custom("Quicksand-SemiBold", size: 17))
                .foregroundStyle(titleColor)
                .frame(maxWidth: .infinity, minHeight: 52)
                .overlay(alignment: .leading) {
                    if let icon {
                        Image(icon)
                            .frame(width: 22, height: 22)
                            .padding(.leading, 19)
                    }
                }
                .background(.white, in: .rect(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(borderColor, lineWidth: 1))
        }
        .buttonStyle(OnboardingScaleStylePublic())
    }
}

/// A full-width text button, such as "Forgot password?".
struct AuthTextButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.custom("Quicksand-Bold", size: 16))
                .foregroundStyle(AuthColor.action)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// "Continue with Apple" and "Continue with Google".
struct SocialSignInButtons: View {
    @Environment(AuthState.self) private var authState
    let onSignedIn: () -> Void
    let onError: (String) -> Void

    @State private var isSigningIn = false

    var body: some View {
        VStack(spacing: 12) {
            AuthOutlineButton(title: "Continue with Apple", icon: "auth-apple", borderColor: Color(hex: "E5E7E3")) {
                signIn(method: "apple") { await authState.signInWithApple() }
            }
            AuthOutlineButton(title: "Continue with Google", icon: "auth-google", borderColor: Color(hex: "E5E7E3")) {
                signIn(method: "google") { await authState.signInWithGoogle() }
            }
        }
        .disabled(isSigningIn)
    }

    private func signIn(method: String, _ attempt: @escaping () async -> (success: Bool, error: String?)) {
        AnalyticsService.shared.track(.signUpMethodSelected(method: method))
        isSigningIn = true
        Task {
            let result = await attempt()
            isSigningIn = false
            if result.success { onSignedIn() } else if let error = result.error { onError(error) }
        }
    }
}

// MARK: - Logo

/// The slanted Reevvv name with speed lines.
struct ReevvvWordmark: View {
    var body: some View {
        Image("reevvv-wordmark")
            .accessibilityLabel("Reevvv")
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Text

struct AuthHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.custom("Quicksand-SemiBold", size: 28))
                .foregroundStyle(AuthColor.title)
                .accessibilityAddTraits(.isHeader)
            AuthBodyText(subtitle)
        }
    }
}

struct AuthBodyText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.custom("Quicksand-Medium", size: 16))
            .lineSpacing(4)
            .foregroundStyle(AuthColor.text)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct AuthErrorText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.custom("Quicksand-SemiBold", size: 14))
            .foregroundStyle(AuthColor.error)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A pale green box, for the address we wrote to and for confirmations.
struct AuthNotice: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.custom("Quicksand-Bold", size: 15))
            .foregroundStyle(AuthColor.action)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(AuthColor.noticeFill, in: .rect(cornerRadius: 14))
    }
}

// MARK: - Fields

enum AuthField: Hashable {
    case firstName, email, password
}

/// A labeled text field. A password field hides its text and gets a Show button.
struct AuthTextField: View {
    let label: String
    @Binding var text: String
    let field: AuthField
    var focus: FocusState<AuthField?>.Binding
    /// Shown in red under the field, which also gets a red outline.
    var error: String? = nil
    var submitLabel: SubmitLabel = .next
    let onSubmit: () -> Void

    @State private var showsPassword = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.custom("Quicksand-SemiBold", size: 14))
                .foregroundStyle(AuthColor.title)

            HStack(spacing: 12) {
                input
                    .font(.custom("Quicksand-Medium", size: 16))
                    .foregroundStyle(AuthColor.title)
                    .keyboardType(field == .email ? .emailAddress : .default)
                    .textInputAutocapitalization(field == .firstName ? .words : .never)
                    .autocorrectionDisabled()
                    .focused(focus, equals: field)
                    .submitLabel(submitLabel)
                    .onSubmit(onSubmit)
                    .accessibilityLabel(label)

                if field == .password {
                    Button(showsPassword ? "Hide" : "Show") { showsPassword.toggle() }
                        .font(.custom("Quicksand-Bold", size: 14))
                        .foregroundStyle(AuthColor.action)
                        .buttonStyle(.plain)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                        .accessibilityLabel(showsPassword ? "Hide password" : "Show password")
                }
            }
            .padding(.horizontal, 15)
            .frame(minHeight: 50)
            .background(.white, in: .rect(cornerRadius: 13))
            .contentShape(.rect)
            .onTapGesture { focus.wrappedValue = field } // anywhere in the box, not just on the text
            .overlay(
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(error == nil ? AuthColor.border : AuthColor.error, lineWidth: 1)
            )

            if let error { AuthErrorText(error) }
        }
        .id(field)
    }

    @ViewBuilder private var input: some View {
        if field == .password && !showsPassword {
            SecureField("", text: $text)
        } else {
            TextField("", text: $text)
        }
    }
}

// MARK: - Form screen

/// A white scrolling screen with the app's back button, which keeps the field being edited above the keyboard.
struct AuthFormScreen<Content: View>: View {
    var focusedField: AuthField? = nil
    @ViewBuilder let content: Content

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 24)
                    .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: focusedField) { _, field in
                guard let field else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { // once the keyboard has opened
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(field, anchor: .center) }
                }
            }
        }
        .background(Color.white.ignoresSafeArea())
        .toolbarBackground(.hidden, for: .navigationBar)
        .standardBackButton()
    }
}

// MARK: - Helpers

enum AuthValidation {
    /// Whether the text looks like an address, such as name@example.com.
    static func isEmail(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespaces)
            .wholeMatch(of: /[^\s@]+@[^\s@.]+(\.[^\s@.]+)*\.[^\s@.]{2,}/) != nil
    }

    static let emailMessage = "Enter a valid email address."
}

struct OnboardingScaleStylePublic: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.easeInOut(duration: 0.15), value: configuration.isPressed)
    }
}
