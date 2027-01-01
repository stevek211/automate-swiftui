import SwiftUI

/// The Service Logbook for a car: its plan once there is a schedule, otherwise an honest
/// "still getting it" or "couldn't find it". Never someone else's schedule.
struct ServicePlanScreen: View {
    let vehicle: Vehicle
    /// Opened from the vehicle's page, where a logged visit leads to its receipt.
    var showsReceiptAfterLogging = false
    @Environment(AppState.self) private var appState
    /// Coming back from a screen opened from the plan isn't another visit.
    @State private var hasTrackedView = false

    private var items: [OEMScheduleItemInput]? {
        if let schedule = appState.oemSchedule(for: vehicle.id), !schedule.isEmpty { return schedule }
        return appState.isDemo ? ServicePlanBuilder.demoItems : nil
    }

    var body: some View {
        content
            .onAppear {
                guard !hasTrackedView else { return }
                hasTrackedView = true
                AnalyticsService.shared.track(.servicePlanViewed(hasSchedule: items != nil))
            }
    }

    @ViewBuilder
    private var content: some View {
        if let items {
            ServicePlanView(
                vehicle: appState.vehicles.first { $0.id == vehicle.id } ?? vehicle,
                oemItems: items,
                sources: appState.oemSources(for: vehicle.id),
                serviceLogs: appState.serviceLogs.filter { $0.vehicleId == vehicle.id }.sorted { $0.date > $1.date },
                showsReceiptAfterLogging: showsReceiptAfterLogging
            )
            .id(vehicle.id)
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

/// A service with no mileage of its own: the car's dashboard decides, or the guide only describes when.
struct DashboardService: Identifiable, Hashable {
    let name: String
    let action: ServiceAction
    let category: String
    let rangeMiles: [Int]?
    /// The guide's words: "Service B", "Each time you add fuel".
    var when: String? = nil
    var note: String? = nil
    var fromGuide = false

    init(_ item: OEMScheduleItemInput) {
        name = item.name
        action = item.action
        category = item.category
        rangeMiles = item.rangeMiles
        when = item.when
        note = item.note
        fromGuide = item.fromGuide == true
    }

    var id: String { "\(name)|\(action.rawValue)|\(note ?? "")|\(when ?? "")" }

    /// At the end of the row: what dealers say, or a short code from the dashboard.
    var trailingText: String? {
        if let rangeMiles, rangeMiles.count == 2 { return "\(rangeMiles[0].formatted()) to \(rangeMiles[1].formatted()) mi" }
        return when.flatMap { $0.count <= 12 ? $0 : nil }
    }

    /// Under the name: what to do, when, and any condition.
    var detail: String? {
        guard fromGuide else { return nil }
        let longWhen = when.flatMap { $0.count > 12 ? $0 : nil }
        return ([action.displayText.capitalized.replacingOccurrences(of: "Top Up", with: "Top up"), longWhen, note] as [String?])
            .compactMap { $0 }.joined(separator: ". ")
    }
}

struct DashboardServicesSection: View {
    let title: String
    let detail: String
    let services: [DashboardService]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LogbookSectionTitle(title)
            Text(detail)
                .font(.quicksand(.medium, size: 13))
                .foregroundStyle(ServicePlanPalette.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            ShortList(services) { service in
                HStack(spacing: 11) {
                    ServiceItemIconView(name: service.name, category: service.category, action: service.action)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(service.name)
                            .font(.quicksand(.medium, size: 15))
                            .foregroundStyle(ServicePlanPalette.textPrimary)
                        if let detail = service.detail { ServiceItemNote(text: detail) }
                    }
                    Spacer(minLength: 8)
                    if let text = service.trailingText {
                        Text(text)
                            .font(.quicksand(.semibold, size: 13))
                            .foregroundStyle(ServicePlanPalette.textPrimary)
                            .multilineTextAlignment(.trailing)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 8)
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(ServicePlanPalette.borderLight)
                        .frame(height: 1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
    }
}

struct LogbookSectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.quicksand(.semibold, size: 13))
            .foregroundStyle(ServicePlanPalette.textMuted)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Rows under a line. Some guides list dozens, so only the first few show until asked.
struct ShortList<Item: Identifiable, Row: View>: View {
    private let items: [Item]
    private let row: (Item) -> Row
    @State private var showsAll = false

    init(_ items: [Item], @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items
        self.row = row
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(ServicePlanPalette.borderLight)
                .frame(height: 1)
            ForEach(showsAll || items.count <= 6 ? items : Array(items.prefix(5))) { row($0) }
            if items.count > 6 {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showsAll.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Text(showsAll ? "Show fewer" : "Show all \(items.count)")
                            .font(.quicksand(.semibold, size: 14))
                        Image(showsAll ? "logbook-icon-up" : "logbook-icon-down")
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(ServicePlanPalette.teal)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Services with no mileage to show, and why.
struct ServicesWithoutMileage: View {
    let title: String
    let detail: String
    let names: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LogbookSectionTitle(title)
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
