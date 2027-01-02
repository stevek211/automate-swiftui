import SwiftUI

/// Reevvv Plus, shown when someone reaches a limit of the free plan: adding a second car (Figma 374:13)
/// or scanning a receipt with no free scans left (Figma 375:293).
/// Only the screen for now: nothing is charged, and the prices are typed in here. At launch the plans,
/// Restore and the main button need to go through the App Store.
struct PaywallView: View {
    /// While friends test on TestFlight, the main button skips payment and carries on.
    /// Its label says so. Set to false once buying works.
    static let isBypassedForTesting = true

    @Environment(\.dismiss) private var dismiss
    @State private var plan: PlusPlan = .yearly

    enum Reason: String { case secondVehicle = "second vehicle", noScansLeft = "no scans left" }

    let reason: Reason
    /// Runs just before the screen closes, when the person may go on with what they were doing.
    let onUnlock: () -> Void
    /// Runs just before the screen closes, when they'd rather type the service in. Only offered for scans.
    var onEnterManually: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                switch reason {
                case .secondVehicle: vehicleIntro
                case .noScansLeft: scanIntro
                }
                PlanComparison(reason: reason)
            }
            .overlay(alignment: .top) { topButtons } // scrolls too, so the title never slides under it
            .padding(.horizontal, 16)
            .padding(.bottom, 11)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .background {
            VStack(spacing: 0) {
                LinearGradient(colors: [.agBorder, .agBackground], startPoint: .top, endPoint: .bottom)
                    .frame(height: 280)
                Color.agBackground
            }
            .ignoresSafeArea()
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .tracksView(.paywallViewed(reason: reason.rawValue))
    }

    private func trackChoice(_ choice: String) {
        AnalyticsService.shared.track(.paywallAnswered(reason: reason.rawValue, choice: choice, plan: plan.title))
    }

    private var vehicleIntro: some View {
        VStack(spacing: 0) {
            Image(decorative: "paywall-cars")
                .padding(.top, -14) // the artwork has empty space above the cars
            title("Every car. One garage.", size: 30)
                .padding(.top, -6)
            subtitle("Your free plan covers one vehicle.\nAdd unlimited vehicles with Reevvv Plus.", size: 15)
                .padding(.top, 5)
        }
        .padding(.bottom, 16)
    }

    private var scanIntro: some View {
        VStack(spacing: 0) {
            Image(decorative: "paywall-scan")
                .offset(x: 13) // centers the phone, not the whole drawing
                .padding(.top, -7)
            title("Keep scanning receipts", size: 28)
                .padding(.top, 7)
            subtitle("You’ve used all \(AppState.freeScanLimit) free scans. With Reevvv Plus,\nscan as many receipts as you like.", size: 14)
                .lineSpacing(2.5)
                .padding(.top, 6)
            Button {
                trackChoice("enter manually")
                onEnterManually()
                dismiss()
            } label: {
                Text("Enter manually for free")
                    .font(.quicksandScaled(.medium, size: 15))
                    .foregroundStyle(Color.plusGreen)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func title(_ text: String, size: CGFloat) -> some View {
        Text(text)
            .font(.quicksandScaled(.semibold, size: size))
            .foregroundStyle(Color.plusInk)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityAddTraits(.isHeader)
    }

    private func subtitle(_ text: String, size: CGFloat) -> some View {
        Text(text)
            .font(.quicksandScaled(.semibold, size: size))
            .foregroundStyle(Color.plusMuted)
            .multilineTextAlignment(.center)
    }

    private var topButtons: some View {
        HStack {
            Button {
                trackChoice("close")
                dismiss()
            } label: { Image("paywall-icon-close") }
                .accessibilityLabel("Close")
            Spacer()
            Button {
                // Nothing to restore until purchases exist.
            } label: {
                Text("Restore")
                    .font(.quicksandScaled(.semibold, size: 15))
                    .foregroundStyle(Color.plusMuted)
                    .frame(width: 88, height: 44)
                    .background(Color.agCard, in: .capsule)
            }
            .accessibilityLabel("Restore purchases")
        }
        .buttonStyle(ScaleButtonStyle())
    }

    // MARK: - Plans and main button

    private var footer: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ForEach(PlusPlan.allCases) { option in
                    PlanCard(plan: option, isSelected: plan == option) { plan = option }
                }
            }
            .fixedSize(horizontal: false, vertical: true) // both cards as tall as the taller one

            Button {
                trackChoice("get plus")
                guard Self.isBypassedForTesting else { return } // buying goes here
                onUnlock()
                dismiss()
            } label: {
                Text(Self.isBypassedForTesting ? "Get Reevvv Plus (Bypass for test)" : "Get Reevvv Plus")
                    .font(.quicksandScaled(.bold, size: 17))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Color.plusGreen, in: .capsule)
            }
            .buttonStyle(ScaleButtonStyle())
            .padding(.top, 16)

            Text("Renews \(plan.title.lowercased()). Cancel anytime.")
                .font(.quicksandScaled(.semibold, size: 14))
                .foregroundStyle(Color.agMutedForeground)
                .padding(.top, 6)

            HStack(spacing: 35) {
                legalLink("Terms")
                legalLink("Privacy")
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
        .background(Color.agBackground.ignoresSafeArea())
    }

    private func legalLink(_ title: String) -> some View {
        Button {
            // Policy URLs not set up yet (same as in Settings).
        } label: {
            Text(title)
                .font(.quicksandScaled(.medium, size: 13))
                .foregroundStyle(Color.plusGreen)
                .contentShape(Rectangle().inset(by: -12))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Plans

private enum PlusPlan: CaseIterable, Identifiable {
    case yearly, monthly

    var id: Self { self }
    var title: String { self == .yearly ? "Yearly" : "Monthly" }
    var price: String { self == .yearly ? "$12.99" : "$2.99" }
    var period: String { self == .yearly ? "/yr" : "/mo" }
    var savings: String? { self == .yearly ? "Save 64%" : nil }
    var perMonth: String? { self == .yearly ? "$1.08 per month" : nil }
}

private struct PlanCard: View {
    let plan: PlusPlan
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text(plan.title)
                        .font(.quicksandScaled(.semibold, size: 15))
                        .foregroundStyle(Color.plusMuted)
                    if let savings = plan.savings {
                        Text(savings)
                            .font(.quicksandScaled(.bold, size: 12))
                            .foregroundStyle(Color.plusGreen)
                            .padding(.horizontal, 6)
                            .frame(minHeight: 22)
                            .background(Color(hex: "D0EBE4"), in: .rect(cornerRadius: 7))
                    }
                }
                .frame(minHeight: 22)
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Text(plan.price)
                        .font(.quicksandScaled(.semibold, size: 24))
                        .foregroundStyle(Color.plusInk)
                    Text(plan.period)
                        .font(.quicksandScaled(.semibold, size: 14))
                        .foregroundStyle(Color.plusMuted)
                }
                .padding(.top, 2)
                if let perMonth = plan.perMonth {
                    Text(perMonth)
                        .font(.quicksandScaled(.semibold, size: 13))
                        .foregroundStyle(Color.plusMuted)
                        .padding(.top, 5)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.leading, 15)
            .padding(.trailing, 10)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 102, maxHeight: .infinity, alignment: .topLeading)
            .background(isSelected ? Color(hex: "ECF6F3") : .agCard, in: shape)
            .overlay {
                shape.strokeBorder(isSelected ? Color.plusGreen : Color(hex: "D4DAD6"), lineWidth: isSelected ? 1.5 : 1)
            }
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Color.plusGreen, in: .circle)
                        .offset(x: -4, y: -7)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Free and Plus side by side

private struct PlanComparison: View {
    private enum Value {
        case text(String), included, missing

        var spoken: String {
            switch self {
            case .text(let text): text
            case .included: "included"
            case .missing: "not included"
            }
        }
    }

    let reason: PaywallView.Reason

    private typealias Feature = (name: String, free: Value, plus: Value)

    /// The limit they've just reached comes first and is highlighted.
    private var features: [Feature] {
        let vehicles: Feature = ("Vehicles in Garage", .text("1"), .text("Unlimited"))
        let scans: Feature = ("Receipt scanning", .text("\(AppState.freeScanLimit) scans"), .text("Unlimited"))
        return (reason == .secondVehicle ? [vehicles, scans] : [scans, vehicles]) + otherFeatures
    }

    private let otherFeatures: [Feature] = [
        ("AI Diagnose", .text("Limited"), .text("Expanded")),
        ("Manual service logs", .included, .included),
        ("Service history", .included, .included),
        ("Service plan & reminders", .included, .included),
        ("Vehicle documents", .included, .included),
        ("Learn", .included, .included),
        ("Vehicle history report", .missing, .included),
    ]

    var body: some View {
        // The scan screen has one more line above the table, so its rows sit closer together.
        VStack(spacing: reason == .secondVehicle ? 3 : 0) {
            row {
                Text("Features").foregroundStyle(Color.plusMuted)
            } free: {
                Text("Free").foregroundStyle(Color.plusMuted)
            } plus: {
                Text("Plus").foregroundStyle(Color.plusGreen)
            }
            .font(.quicksandScaled(.bold, size: 15))
            .accessibilityHidden(true) // each row says which is which

            ForEach(features.indices, id: \.self) { index in
                let feature = features[index]
                let isHighlighted = index == 0 // the reason they're seeing this screen
                row {
                    Text(feature.name)
                        .font(.quicksandScaled(isHighlighted ? .bold : .semibold, size: 14))
                        .foregroundStyle(Color.plusInk)
                } free: {
                    label(feature.free, weight: isHighlighted ? .bold : .semibold)
                        .foregroundStyle(Color.plusMuted)
                } plus: {
                    label(feature.plus, weight: .bold)
                        .foregroundStyle(Color.plusGreen)
                }
                .background(isHighlighted ? Color(hex: "EFF8F5") : .clear)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(feature.name). Free: \(feature.free.spoken). Plus: \(feature.plus.spoken).")
            }
        }
        .padding(.top, reason == .secondVehicle ? 10 : 7)
        .padding(.bottom, 7)
        .background {
            RoundedRectangle(cornerRadius: 28)
                .fill(Color.agCard)
                .shadow(color: Color(hex: "00261F").opacity(0.07), radius: 11, y: 6)
        }
    }

    private func row(
        @ViewBuilder name: () -> some View, @ViewBuilder free: () -> some View, @ViewBuilder plus: () -> some View
    ) -> some View {
        HStack(spacing: 0) {
            name().frame(maxWidth: .infinity, alignment: .leading)
            free().frame(width: 72)
            plus().frame(width: 94)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(minHeight: 27)
    }

    @ViewBuilder
    private func label(_ value: Value, weight: QuicksandWeight) -> some View {
        switch value {
        case .text(let text): Text(text).font(.quicksandScaled(weight, size: 13))
        case .included: Image(systemName: "checkmark").font(.system(size: 11, weight: .medium))
        case .missing: Text("–").font(.quicksandScaled(weight, size: 13))
        }
    }
}

private extension Color {
    static let plusGreen = Color(hex: "216D63")
    static let plusInk = Color(hex: "183B39")
    static let plusMuted = Color(hex: "546563")
}

#Preview("Second vehicle") {
    PaywallView(reason: .secondVehicle) {}
}

#Preview("No scans left") {
    PaywallView(reason: .noScansLeft) {}
}
