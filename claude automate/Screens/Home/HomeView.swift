import SwiftUI

// MARK: - Home palette (Figma "Automate — Screens & Type" › Home, node 3:2)

private extension Color {
    static var homeInk: Color { theme.heading }              // headings, values
    static var homeInkSoft: Color { theme.heading.opacity(0.8) }
    static var homeSubtitle: Color { theme.mutedText }
    static var homeLabel: Color { theme.mutedText }
    static var homeHairline: Color { theme.hairline }
    static var homeCardFill: Color { theme.card }
    static var homeCardBorder: Color { theme.border }
}

struct HomeView: View {
    @Environment(AppState.self) private var appState
    @Environment(AuthState.self) private var authState
    /// Which Vehicle Detail tab to push; nil = not showing.
    @State private var detailDestination: VehicleDetailView.MaintenanceView?
    @State private var showServicePlan = false

    var body: some View {
        ScrollView {
            if let vehicle = appState.selectedVehicle ?? appState.vehicles.first {
                content(for: vehicle)
            } else {
                VStack(spacing: 0) {
                    header(vehicle: nil)
                    homeEmptyState
                }
                .padding(.horizontal, 24)
            }
        }
        .scrollIndicators(.hidden)
        .appBackground()
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $detailDestination) { tab in
            if let vehicle = appState.selectedVehicle ?? appState.vehicles.first {
                VehicleDetailView(vehicle: vehicle, openTo: tab)
            }
        }
        // Same Service Logbook screen as Vehicle Detail's "Service Plan" button.
        .fullScreenCover(isPresented: $showServicePlan) {
            if let vehicle = appState.selectedVehicle ?? appState.vehicles.first {
                NavigationStack {
                    ServicePlanScreen(vehicle: vehicle)
                }
            }
        }
    }

    // MARK: - Layout

    private func content(for vehicle: Vehicle) -> some View {
        let summary = HomeVehicleSummary(vehicle: vehicle, appState: appState)

        return VStack(alignment: .leading, spacing: 0) {
            header(vehicle: vehicle)

            titleBlock(vehicle)
                .padding(.top, 22)

            HomeHeroCarousel()
                .padding(.horizontal, -24) // photo runs edge to edge
                .padding(.top, 12)

            statsCard(summary, vehicle: vehicle)

            servicesGrid
                .padding(.top, 22)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 32)
    }

    // MARK: - Header

    /// Name on the left, plain icons on the right.
    private func header(vehicle: Vehicle?) -> some View {
        HStack(spacing: 4) {
            // Temporary text until there's a real logo.
            Text("Reevvv")
                .font(.system(size: 28, weight: .black, design: .serif))
                .tracking(-0.8)
                .foregroundStyle(Color.homeInk)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            // Nothing to switch between with one car; Garage has "Add Another Car".
            if appState.vehicles.count > 1 {
                VehicleSwitcherButton()
            }
            bellButton(alertCount: vehicle.map(alertCount(for:)) ?? 0)
        }
        .padding(.trailing, -9) // lines the bell itself up with the page margin
        .padding(.top, 16)
    }

    /// Services overdue or coming up soon: the ones the alerts sheet shows as cards.
    private func alertCount(for vehicle: Vehicle) -> Int {
        appState.maintenanceItems(for: vehicle.id)
            .count { $0.status == .overdue || $0.status == .dueSoon }
    }

    private func bellButton(alertCount: Int) -> some View {
        Button { appState.showServiceAlerts = true } label: {
            Image("home-topbar-bell")
                .foregroundStyle(Color.homeInk)
                .frame(width: 44, height: 44)
                .overlay(alignment: .topTrailing) {
                    if alertCount > 0 {
                        Text(alertCount > 9 ? "9+" : "\(alertCount)")
                            .font(.quicksand(.bold, size: 11))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Color.theme.brand, in: Capsule())
                            .overlay(Capsule().stroke(Color.theme.background, lineWidth: 2))
                            .offset(x: -1, y: 2)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityLabel("Notifications")
        .accessibilityValue(alertCount > 0 ? "\(alertCount) \(alertCount == 1 ? "service needs" : "services need") attention" : "")
    }

    // MARK: - Title

    private func titleBlock(_ vehicle: Vehicle) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(vehicle.make)
                .font(.quicksand(.semibold, size: 18))
                .foregroundStyle(Color.homeInkSoft)
                .padding(.trailing, 90) // clear the Edit button

            Text(vehicle.model)
                .font(.quicksand(.bold, size: 28))
                .foregroundStyle(Color.homeInk)
                .lineLimit(1)
                .minimumScaleFactor(0.6)

            Text(Self.subtitle(for: vehicle))
                .font(.quicksand(.semibold, size: 16))
                .foregroundStyle(Color.homeSubtitle)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            Button { appState.showEditVehicle = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "pencil")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Edit")
                        .font(.quicksand(.semibold, size: 13))
                }
                .foregroundStyle(Color.homeInk.opacity(0.7))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .homeFloating(cornerRadius: 16)
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Edit vehicle details")
        }
    }

    static func subtitle(for vehicle: Vehicle) -> String {
        [String(vehicle.year), vehicle.trim]
            .compactMap { $0?.isEmpty == false ? $0 : nil }
            .joined(separator: " · ")
    }

    // MARK: - Stats

    private func statsCard(_ summary: HomeVehicleSummary, vehicle: Vehicle) -> some View {
        VStack(spacing: 14) {
            statColumns(summary)

            Rectangle()
                .fill(Color.homeHairline)
                .frame(height: 1)

            mileageFreshnessRow(summary, vehicle: vehicle)
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 16)
        .homeCard(cornerRadius: 20)
    }

    /// Fresh: "Odometer updated 3 weeks ago · Update". After 28 days: a one-tap check-in.
    @ViewBuilder
    private func mileageFreshnessRow(_ summary: HomeVehicleSummary, vehicle: Vehicle) -> some View {
        if summary.mileageIsStale {
            mileageCheckInPrompt(summary, vehicle: vehicle)
        } else {
            Button { appState.showMileageUpdater = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .font(.system(size: 12, weight: .medium))
                    Text(summary.mileageUpdatedText)
                        .font(.quicksand(.medium, size: 12))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 8)
                    Text("Update")
                        .font(.quicksand(.bold, size: 12))
                        .foregroundStyle(Color.homeInk)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.homeInk)
                }
                .foregroundStyle(Color.homeLabel)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(summary.mileageUpdatedText). Update odometer")
        }
    }

    /// "Is your odometer about 48,100 mi?" with Yes / Enter exact (GoodRx/Noom-style confirm).
    private func mileageCheckInPrompt(_ summary: HomeVehicleSummary, vehicle: Vehicle) -> some View {
        let estimate = summary.estimatedMileage
        let question = estimate.map { "Is your odometer about \($0.formatted()) mi?" }
            ?? "Is \(summary.mileage.formatted()) mi still right?"
        let hint = estimate != nil
            ? "Based on ~\(summary.annualMiles.formatted()) mi a year. Check your dashboard to be exact."
            : "Check your dashboard. Keeping it current keeps your service plan accurate."

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "timer")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.agWarning)
                Text(question)
                    .font(.quicksand(.medium, size: 15))
                    .foregroundStyle(Color.homeInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Button {
                    confirmMileage(estimate, vehicle: vehicle)
                } label: {
                    Text(estimate != nil ? "Yes, about right" : "Yes, still right")
                        .font(.quicksand(.semibold, size: 13))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(Color.theme.secondary, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.black.opacity(0.3), lineWidth: 1))
                }
                .buttonStyle(ScaleButtonStyle())

                Button { appState.showMileageUpdater = true } label: {
                    Text("Enter exact")
                        .font(.quicksand(.semibold, size: 13))
                        .foregroundStyle(Color.homeInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(Color.homeCardFill, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.homeCardBorder, lineWidth: 1))
                }
                .buttonStyle(ScaleButtonStyle())
            }

            Text(hint)
                .font(.quicksand(.regular, size: 11))
                .foregroundStyle(Color.homeLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func confirmMileage(_ estimate: Int?, vehicle: Vehicle) {
        if let estimate {
            appState.updateMileage(estimate, for: vehicle.id)
        } else {
            appState.confirmMileage(for: vehicle.id)
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if !appState.isDemo,
           let userId = authState.currentUser?.id,
           let saved = appState.vehicles.first(where: { $0.id == vehicle.id }) {
            Task { await SupabaseManager.upsertVehicle(saved, userId: userId) }
        }
    }

    private func statColumns(_ summary: HomeVehicleSummary) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Button { appState.showMileageUpdater = true } label: {
                HomeStatColumn(
                    icon: "home-icon-speedometer",
                    value: summary.mileage.formatted(),
                    unit: "mi",
                    label: "Estimated Mileage"
                )
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Edit odometer, currently \(summary.mileage.formatted()) miles")

            divider

            Button {
                if summary.opensLogbook { showServicePlan = true } else { appState.showServiceAlerts = true }
            } label: {
                HomeStatColumn(
                    icon: "home-icon-calendar",
                    value: summary.statusText,
                    unit: nil,
                    label: "Maintenance Status"
                )
            }
            .buttonStyle(ScaleButtonStyle())

            divider

            HomeStatColumn(
                icon: "home-icon-wrench",
                value: summary.nextServiceMileage?.formatted() ?? "—",
                unit: summary.nextServiceMileage == nil ? nil : "mi",
                label: "Next service"
            )
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.homeHairline)
            .frame(width: 1, height: 72)
    }

    // MARK: - Services grid

    private var servicesGrid: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 14) {
                serviceHistoryCard
                carDocumentsCard
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: 14) {
                HomeServiceTile(
                    image: "home-log-service",
                    imageSize: 62,
                    title: "Log service",
                    subtitle: "Record maintenance done"
                ) { appState.showQuickLog = true }

                HomeServiceTile(
                    image: "home-diagnose",
                    imageSize: 49,
                    title: "Diagnose",
                    subtitle: "Dashboard lights and noises"
                ) {
                    appState.learnTab = .diagnose
                    appState.selectedTab = .learn
                }
            }
            .frame(maxWidth: .infinity)
        }
        // Size the row to its tallest column so Car documents can fill to the bottom edge.
        .fixedSize(horizontal: false, vertical: true)
    }

    private var serviceHistoryCard: some View {
        Button { showServicePlan = true } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text("Service\nhistory")
                    .font(.quicksand(.semibold, size: 16))
                    .foregroundStyle(Color.homeInk)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Image("home-service-history")
                    .resizable()
                    .frame(width: 86, height: 86)

                HStack(alignment: .center) {
                    Text("View maintenance\nlog")
                        .font(.quicksand(.medium, size: 12))
                        .foregroundStyle(Color.homeLabel)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Image("home-icon-chevron-right")
                }
            }
            .homeTilePadding()
            .homeCard(cornerRadius: 22)
        }
        .buttonStyle(ScaleButtonStyle())
    }

    private var carDocumentsCard: some View {
        Button { detailDestination = .documents } label: {
            VStack(alignment: .leading, spacing: 1) {
                Image("home-car-documents")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 49, height: 30.38)

                Text("Car documents")
                    .font(.quicksand(.semibold, size: 16))
                    .foregroundStyle(Color.homeInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 75, maxHeight: .infinity, alignment: .leading)
            .homeCard(cornerRadius: 22)
        }
        .buttonStyle(ScaleButtonStyle())
    }

    // MARK: - Empty State

    var homeEmptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "car.fill")
                .font(.system(size: 36))
                .foregroundStyle(Color.agMutedForeground.opacity(0.3))

            Text("Welcome to AutoMate")
                .font(.quicksand(.bold, size: 16))
                .foregroundStyle(Color.homeInk)

            Text("Add your car to get started with maintenance tracking and diagnostics.")
                .font(.quicksand(.regular, size: 13))
                .foregroundStyle(Color.agMutedForeground)
                .multilineTextAlignment(.center)

            Button {
                appState.showAddVehicle = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Add Your Car")
                        .font(.quicksand(.bold, size: 14))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.homeInk)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(ScaleButtonStyle())

            if !appState.isDemo {
                Button {
                    withAnimation(.spring(duration: 0.25)) {
                        appState.isDemo = true
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "eye.fill")
                            .font(.system(size: 12))
                        Text("Explore demo")
                            .font(.quicksand(.medium, size: 13))
                    }
                    .foregroundStyle(Color.agMutedForeground)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 48)
    }
}

// MARK: - Vehicle summary
//
// Placeholder derivations so nothing on Home is hard-coded. The real
// maintenance-status / next-service logic will be refined later.

struct HomeVehicleSummary {
    let mileage: Int
    let statusText: String
    /// No alerts and nothing to judge the car against: the logbook explains why.
    let opensLogbook: Bool
    let nextServiceMileage: Int?
    let mileageUpdatedText: String
    /// True after MileageReminder.staleAfterDays (28) without an update, or when unknown.
    let mileageIsStale: Bool
    /// Likely current odometer from the yearly-miles choice; nil if we don't know when it was read.
    let estimatedMileage: Int?
    let annualMiles: Int

    init(vehicle: Vehicle, appState: AppState, now: Date = .now) {
        // Estimated mileage = the odometer entered when the car was added
        // (updated via the mileage sheet).
        mileage = vehicle.mileage
        mileageIsStale = MileageReminder.isStale(vehicle, now: now)
        estimatedMileage = MileageReminder.estimatedMileage(for: vehicle, now: now)
        annualMiles = MileageReminder.annualMiles(for: vehicle)

        if let updated = vehicle.mileageUpdatedAt {
            if Calendar.current.isDate(updated, inSameDayAs: now) {
                mileageUpdatedText = "Odometer updated today"
            } else {
                let formatter = RelativeDateTimeFormatter()
                formatter.unitsStyle = .full
                mileageUpdatedText = "Odometer updated \(formatter.localizedString(for: updated, relativeTo: now))"
            }
        } else {
            mileageUpdatedText = "Odometer not confirmed yet"
        }

        let overdue = appState.overdueItems(for: vehicle.id).count
        let dueSoon = appState.dueSoonItems(for: vehicle.id).count
        opensLogbook = overdue + dueSoon == 0 && !appState.canTellWhatsDue(for: vehicle.id)
        if overdue > 0 {
            statusText = overdue == 1 ? "1 overdue" : "\(overdue) overdue"
        } else if dueSoon > 0 {
            statusText = "Due soon"
        } else if !appState.isDemo, (appState.oemSchedule(for: vehicle.id) ?? []).isEmpty {
            // Nothing to judge the car against yet, so don't say it's fine.
            let lookup = appState.scheduleLookup(for: vehicle.id)
            statusText = lookup?.isForTomorrow == true ? "Waiting" : lookup?.isWaiting == true ? "Loading…" : "No schedule"
        } else if opensLogbook {
            // Only the car's own dashboard knows what's due.
            statusText = "See logbook"
        } else {
            statusText = "All good"
        }

        nextServiceMileage = Self.nextServiceMileage(vehicle: vehicle, appState: appState)
    }

    /// Next milestone from the same plan the Service Logbook shows, so Home and the
    /// logbook always agree.
    private static func nextServiceMileage(vehicle: Vehicle, appState: AppState) -> Int? {
        let current = vehicle.mileage
        if let schedule = appState.oemSchedule(for: vehicle.id), !schedule.isEmpty {
            let plan = ServicePlanBuilder.build(items: schedule, currentMileage: current)
            if let next = plan.upcomingMilestones.first?.mileage { return next }
        }
        return appState.maintenanceItems(for: vehicle.id)
            .compactMap(\.dueMileage)
            .filter { $0 > current }
            .min()
    }
}

// MARK: - Hero car image (front three-quarter)

private struct HomeHeroCarImage: View {
    let vehicle: Vehicle

    static let bandAspect = CarPhoto<EmptyView>.aspect

    var body: some View {
        CarPhoto(vehicle: vehicle) {
            Image("car-illustration")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .padding(24)
                .opacity(0.6)
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(Self.bandAspect, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(vehicle.color) \(vehicle.make) \(vehicle.model)")
    }
}

// MARK: - Hero carousel (swipe between cars)

private struct HomeHeroCarousel: View {
    @Environment(AppState.self) private var appState

    private var selection: Binding<UUID?> {
        Binding(
            get: { appState.selectedVehicleId ?? appState.vehicles.first?.id },
            set: { newValue in
                withAnimation(.easeInOut(duration: 0.2)) { appState.selectedVehicleId = newValue }
            }
        )
    }

    var body: some View {
        let vehicles = appState.vehicles

        VStack(spacing: 6) {
            Group {
                if vehicles.count > 1 {
                    TabView(selection: selection) {
                        ForEach(vehicles) { vehicle in
                            HomeHeroCarImage(vehicle: vehicle)
                                .tag(Optional(vehicle.id))
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .aspectRatio(HomeHeroCarImage.bandAspect, contentMode: .fit)
                } else if let vehicle = vehicles.first {
                    HomeHeroCarImage(vehicle: vehicle)
                }
            }

            if vehicles.count > 1 {
                pageDots(vehicles)
            }
        }
        .padding(.bottom, vehicles.count > 1 ? 10 : 18) // dots carry 8pt of tap padding
    }

    /// Mercedes-style dots so a second car is discoverable without opening the switcher menu.
    private func pageDots(_ vehicles: [Vehicle]) -> some View {
        let current = selection.wrappedValue
        return HStack(spacing: 6) {
            ForEach(vehicles) { vehicle in
                let isCurrent = vehicle.id == current
                Capsule()
                    .fill(isCurrent ? Color.homeInk : Color.theme.borderStrong)
                    .frame(width: isCurrent ? 18 : 6, height: 6)
                    .padding(.vertical, 8) // larger tap target
                    .contentShape(Rectangle())
                    .onTapGesture { selection.wrappedValue = vehicle.id }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: current)
        .accessibilityElement()
        .accessibilityLabel("Car \((vehicles.firstIndex { $0.id == current } ?? 0) + 1) of \(vehicles.count)")
        .accessibilityHint("Swipe the car photo to switch cars")
    }
}

// MARK: - Vehicle switcher

private struct VehicleSwitcherButton: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        Menu {
            ForEach(appState.vehicles) { vehicle in
                Button {
                    appState.selectedVehicleId = vehicle.id
                } label: {
                    if vehicle.id == appState.selectedVehicleId {
                        Label(vehicle.displayName, systemImage: "checkmark")
                    } else {
                        Text(vehicle.displayName)
                    }
                }
            }
            if !appState.vehicles.isEmpty {
                Divider()
                Button {
                    appState.showEditVehicle = true
                } label: {
                    Label("Edit vehicle details", systemImage: "pencil")
                }
            }
            Button {
                appState.showAddVehicle = true
            } label: {
                Label("Add vehicle", systemImage: "plus")
            }
        } label: {
            Image("home-topbar-car-switcher")
                .foregroundStyle(Color.homeInk)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Switch car")
    }
}

// MARK: - Stat column

private struct HomeStatColumn: View {
    let icon: String
    let value: String
    let unit: String?
    let label: String

    var body: some View {
        VStack(spacing: 6) {
            Image(icon)
                .frame(width: 24, height: 24)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.quicksand(.semibold, size: 18))
                    .foregroundStyle(Color.homeInk)
                if let unit {
                    Text(unit)
                        .font(.quicksand(.medium, size: 12))
                        .foregroundStyle(Color.homeLabel)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)

            Text(label)
                .font(.quicksand(.regular, size: 13))
                .foregroundStyle(Color.homeLabel)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

// MARK: - Service tile (Log service / Diagnose)

private struct HomeServiceTile: View {
    let image: String
    let imageSize: CGFloat
    let title: String
    let subtitle: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Image(image)
                    .resizable()
                    .frame(width: imageSize, height: imageSize)

                Text(title)
                    .font(.quicksand(.semibold, size: 16))
                    .foregroundStyle(Color.homeInk)

                Text(subtitle)
                    .font(.quicksand(.regular, size: 11))
                    .foregroundStyle(Color.homeLabel)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .homeTilePadding()
            .homeCard(cornerRadius: 22)
        }
        .buttonStyle(ScaleButtonStyle())
    }
}

// MARK: - Surfaces

private extension View {
    /// Shared insets for the picture-over-title tiles.
    func homeTilePadding() -> some View {
        self
            .padding(EdgeInsets(top: 13, leading: 17, bottom: 16, trailing: 14))
            .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    func homeCard(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return self
            .background(Color.homeCardFill, in: shape)
            .overlay(shape.strokeBorder(Color.homeCardBorder, lineWidth: 1))
    }

    /// White header controls (switcher, bell, Edit) that float on a soft shadow.
    func homeFloating(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return self
            .contentShape(shape)
            .background {
                shape
                    .fill(Color.homeCardFill)
                    .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
            }
    }
}

// MARK: – Scale Button Style (matches active:scale-[0.98])
struct ScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.spring(duration: 0.15), value: configuration.isPressed)
    }
}

#Preview {
    let state = AppState()
    state.isDemo = true
    return NavigationStack {
        HomeView()
    }
    .environment(state)
    .environment(AuthState())
}
