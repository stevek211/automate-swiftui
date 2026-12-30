import SwiftUI

/// The Service Logbook for a car: its plan once there is a schedule, otherwise an honest
/// "still getting it" or "couldn't find it". Never someone else's schedule.
struct ServicePlanScreen: View {
    let vehicle: Vehicle
    /// Opened from the vehicle's page, where a logged visit leads to its receipt.
    var showsReceiptAfterLogging = false
    @Environment(AppState.self) private var appState

    private var items: [OEMScheduleItemInput]? {
        if let schedule = appState.oemSchedule(for: vehicle.id), !schedule.isEmpty { return schedule }
        return appState.isDemo ? ServicePlanBuilder.demoItems : nil
    }

    var body: some View {
        if let items {
            ServicePlanView(
                vehicle: vehicle,
                oemItems: items,
                sources: appState.oemSources(for: vehicle.id),
                serviceLogs: appState.serviceLogs(for: vehicle.id),
                showsReceiptAfterLogging: showsReceiptAfterLogging
            )
        } else {
            NoScheduleView(vehicle: vehicle, state: appState.scheduleLookup(for: vehicle.id)?.state ?? .failed) {
                appState.startScheduleLookup(for: vehicle.id)
            }
        }
    }
}

private struct NoScheduleView: View {
    let vehicle: Vehicle
    let state: ScheduleLookup.State
    let onRetry: () -> Void

    private var title: String {
        switch state {
        case .looking: return "Getting your schedule"
        case .serviceOff: return "Still getting your schedule"
        case .waitingForTomorrow, .ownerLimit: return "Your schedule is on its way"
        case .notFound: return "We couldn't find a schedule"
        case .failed: return "We couldn't get your schedule"
        }
    }

    private var message: String {
        let car = "\(String(vehicle.year)) \(vehicle.make) \(vehicle.model)"
        switch state {
        case .looking:
            return "We're getting the service schedule for your \(car). This can take a few minutes. You can keep using the app."
        case .serviceOff:
            return "This is taking longer than usual. The schedule for your \(car) will show up here when it's ready."
        case .waitingForTomorrow:
            return "This is taking longer than usual. Check back tomorrow for your \(car)."
        case .ownerLimit:
            return "You've added as many cars as you can today. Open the app tomorrow and we'll get the schedule for your \(car)."
        case .notFound:
            return "We checked the carmaker's guides and dealer sites for a \(car). We won't guess, so please check your owner's manual for mileages. You can still log your services from Home."
        case .failed:
            return "Something went wrong while getting the schedule for your \(car). Please try again."
        }
    }

    private var isWaiting: Bool { state != .notFound && state != .failed }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text("Service Logbook")
                    .font(.quicksand(.medium, size: 14))
                    .tracking(1.62)
                    .foregroundStyle(ServicePlanPalette.textMuted)
                HStack {
                    BackButton()
                    Spacer()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)

            Spacer()

            VStack(spacing: 14) {
                if state == .looking {
                    ProgressView()
                        .controlSize(.large)
                        .tint(ServicePlanPalette.teal)
                } else {
                    Image(icon: isWaiting ? "clock" : "doc.text.magnifyingglass")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(ServicePlanPalette.teal)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.quicksand(.semibold, size: 20))
                    .foregroundStyle(ServicePlanPalette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .font(.quicksand(.regular, size: 14))
                    .foregroundStyle(ServicePlanPalette.textSecondary)
                    .lineSpacing(3)

                if state == .failed {
                    Button(action: onRetry) {
                        Text("Try again")
                            .font(.quicksand(.semibold, size: 14))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(ServicePlanPalette.textPrimary)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 8)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)

            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .appBackground()
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// Says when a plan isn't from this exact car's own guide.
struct ScheduleLabelBanner: View {
    let label: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(icon: "exclamationmark.circle")
                .font(.system(size: 13, weight: .medium))
                .accessibilityHidden(true)
            Text(label)
                .font(.quicksand(.semibold, size: 13))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(ServicePlanPalette.textPrimary)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color.agWarning.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.agWarning.opacity(0.45), lineWidth: 0.75))
    }
}

/// A service the car's dashboard decides, with what dealers and car sites say if we know it.
struct DashboardService: Identifiable, Hashable {
    let name: String
    let action: ServiceAction
    let category: String
    let rangeMiles: [Int]?

    var id: String { "\(name)|\(action.rawValue)" }

    var rangeText: String? {
        guard let rangeMiles, rangeMiles.count == 2 else { return nil }
        return "\(rangeMiles[0].formatted()) to \(rangeMiles[1].formatted()) mi"
    }
}

struct DashboardServicesSection: View {
    let services: [DashboardService]

    private var hasRanges: Bool { services.contains { $0.rangeText != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("FOLLOW YOUR DASHBOARD")
                .font(.quicksand(.regular, size: 15))
                .foregroundStyle(ServicePlanPalette.textMuted)
                .accessibilityAddTraits(.isHeader)
            Text("Your car tells you when these are due." + (hasRanges ? " Dealers and car sites don't agree on one mileage, so we show the range they give." : ""))
                .font(.quicksand(.regular, size: 13))
                .foregroundStyle(ServicePlanPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 0) {
                ForEach(services) { service in
                    HStack(spacing: 10) {
                        ServiceItemIconView(name: service.name, category: service.category)
                        Text(service.name)
                            .font(.quicksand(.regular, size: 15))
                            .foregroundStyle(ServicePlanPalette.textPrimary)
                        Spacer(minLength: 8)
                        if let range = service.rangeText {
                            Text(range)
                                .font(.quicksand(.semibold, size: 13))
                                .foregroundStyle(ServicePlanPalette.textPrimary)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(Color.black.opacity(0.15))
                            .frame(height: 0.75)
                    }
                }
            }
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(ServicePlanPalette.borderLight)
                    .frame(height: 0.75)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
    }
}

/// Services with no mileage to show, and why.
struct ServicesWithoutMileage: View {
    let title: String
    let detail: String
    let names: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.quicksand(.regular, size: 15))
                .foregroundStyle(ServicePlanPalette.textMuted)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.quicksand(.regular, size: 13))
                .foregroundStyle(ServicePlanPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(names.joined(separator: "  ·  "))
                .font(.quicksand(.medium, size: 14))
                .foregroundStyle(ServicePlanPalette.textPrimary)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
    }
}
