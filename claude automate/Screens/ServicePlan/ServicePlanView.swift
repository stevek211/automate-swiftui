import SwiftUI

private struct CompletedServiceCardState: Equatable {
    let scheduledMileage: Int
    let serviceMileage: Int
    let date: Date
    let items: [Item]

    struct Item: Equatable {
        let name: String
        /// False for an inspection left at "Not checked".
        let isServiced: Bool
    }
}

struct ServicePlanView: View {
    let vehicle: Vehicle
    let sources: [OEMScheduleSource]
    /// Number of logged services for this vehicle — drives the "On record" dots.
    var serviceLogCount: Int = 0
    /// Logged services for this vehicle — used to compute per-milestone progress.
    var serviceLogs: [ServiceLog] = []

    private let milestones: [ServicePlanMilestone]
    private let minimumMileage: Int
    /// Scheduled visits already logged, so they aren't offered as the next one.
    private let visitsDone: Set<Int>
    /// Some intervals are typical estimates because the manufacturer publishes no
    /// fixed mileage (Maintenance Minder / oil-life-monitor cars).
    private var usesTypicalIntervals = false
    /// No source gives this car's oil mileage, so a typical one is shown (see CarScheduleService).
    private var usesTypicalOil = false
    /// The carmaker leaves timing to the dashboard, so some mileages are what dealers usually say.
    private var usesDealerMileages = false
    /// Services the guide schedules only by time, so they have no place on the mileage timeline.
    private var timeBasedServices: [TimeBasedService] = []
    /// Services the car's dashboard decides, and ones we couldn't settle. No mileage is shown for either.
    private var dashboardServices: [DashboardService] = []
    private var unknownServices: [String] = []

    @Environment(AppState.self) private var appState
    @State private var currentMileage: Int
    @State private var showMileageEdit = false
    @State private var showLogSheet = false
    /// The time-based service being logged, wrapped as a visit for the log sheet.
    @State private var timeBasedVisit: ServicePlanMilestone?
    @State private var mileageDraft: String = ""
    @State private var mileageError = false
    @State private var completedService: CompletedServiceCardState?
    @State private var showCompletedItems = true
    /// The "why did my intervals move" tooltip on the completed card.
    @State private var showTimingTooltip = false
    @State private var isOnRecordExpanded = false
    @Environment(\.dismiss) private var dismiss

    init(vehicle: Vehicle, plan: ServicePlan, sources: [OEMScheduleSource] = [], serviceLogs: [ServiceLog] = [], serviceLogCount: Int = 0) {
        self.vehicle = vehicle
        self.sources = sources
        self.serviceLogs = serviceLogs
        self.serviceLogCount = serviceLogCount
        self.milestones = plan.milestones
        self.visitsDone = ServiceStatus.visitsDone(plan.milestones, logs: serviceLogs)
        self.minimumMileage = plan.currentMileage
        self._currentMileage = State(initialValue: plan.currentMileage)
    }

    init(vehicle: Vehicle, oemItems: [OEMScheduleItemInput], sources: [OEMScheduleSource] = [], severeDuty: Bool = false, serviceLogs: [ServiceLog] = [], serviceLogCount: Int = 0) {
        let plan = ServicePlanBuilder.build(items: oemItems, currentMileage: vehicle.mileage, severeDuty: severeDuty)
        self.vehicle = vehicle
        self.sources = sources
        self.serviceLogs = serviceLogs
        self.serviceLogCount = serviceLogCount
        self.milestones = plan.milestones
        self.visitsDone = ServiceStatus.visitsDone(plan.milestones, logs: serviceLogs)
        self.minimumMileage = vehicle.mileage
        self.usesTypicalIntervals = oemItems.contains { $0.usesTypicalInterval && !($0.severeOnly && !severeDuty) }
        self.usesTypicalOil = oemItems.contains { $0.category == "oil" && $0.note?.hasPrefix("Typical mileage") == true }
        self.usesDealerMileages = oemItems.contains { $0.typicalMileageNote != nil }
        self.timeBasedServices = oemItems.compactMap { item in
            guard let interval = item.timeIntervalText, !(item.conditional ?? false),
                  !item.severeOnly || severeDuty else { return nil }
            return TimeBasedService(name: item.name, action: item.action, category: item.category, interval: interval)
        }
        self.dashboardServices = oemItems.filter { $0.timing == .dashboard && !$0.isTimeOnly }
            .map { DashboardService(name: $0.name, action: $0.action, category: $0.category, rangeMiles: $0.rangeMiles) }
        self.unknownServices = oemItems.filter { $0.timing == .unknown }.map(\.name)
        self._currentMileage = State(initialValue: vehicle.mileage)
    }

    private var plan: ServicePlan {
        ServicePlan(
            milestones: milestones, currentMileage: currentMileage,
            visitsDone: visitsDone
        )
    }

    private var nextMilestone: ServicePlanMilestone? {
        plan.upcomingMilestones.first
    }

    private var compactUpcoming: [ServicePlanMilestone] {
        // The completed card stands in for the next one, so the list starts there.
        completedService == nil ? Array(plan.upcomingMilestones.dropFirst()) : plan.upcomingMilestones
    }

    /// `serviceLogCount` is passed in live from the app's logs, so newly saved
    /// services are already counted; adding one for the completed card counted
    /// them twice.
    private var displayedServiceLogCount: Int {
        serviceLogCount
    }

    /// Progress (0–1) through the current mileage interval.
    private var gaugeProgress: Double {
        guard let next = nextMilestone else { return 1 }
        let prev = milestones.last { $0.mileage <= currentMileage }?.mileage ?? 0
        let interval = Double(next.mileage - prev)
        guard interval > 0 else { return 0 }
        return max(0, min(1, Double(currentMileage - prev) / interval))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                navBar
                vehicleHeader
                if let label = sources.compactMap(\.label).first {
                    ScheduleLabelBanner(label: label)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 20)
                }
                statsRow
                dividerLine
                onRecordRow
                mainContent
            }
        }
        .appBackground()
        .toolbar(.hidden, for: .navigationBar)
        .ignoresSafeArea(edges: .bottom)
        .swipeBack { dismiss() }
        // Logging a service can raise the saved odometer.
        .onChange(of: vehicle.mileage) { _, saved in
            withAnimation(.easeInOut(duration: 0.25)) { currentMileage = max(currentMileage, saved) }
        }
    }

    private var navBar: some View {
        ZStack {
            // Centered title
            Text("Service Logbook")
                .font(.quicksand(.semibold, size: 16))
                .foregroundStyle(ServicePlanPalette.textMuted)

            // Back button pinned to the left
            HStack {
                BackButton()

                Spacer()
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    // MARK: - Vehicle Header

    private var vehicleHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(vehicle.year, format: .number.grouping(.never)) · \(vehicle.make)")
                .font(.quicksand(.regular, size: 15))
                .foregroundStyle(ServicePlanPalette.textMuted)
            Text(vehicle.model)
                .font(.quicksand(.semibold, size: 18))
                .foregroundStyle(ServicePlanPalette.textPrimary)
            if usesDealerMileages {
                MaintenanceMinderNote(make: vehicle.make, sources: sources)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    // MARK: - Stats Row

    private var statsRow: some View {
        HStack(alignment: .center, spacing: 20) {
            // Some cars give no mileages at all, so there's nothing to count down to.
            if nextMilestone != nil {
                MilesGauge(
                    milesUntilNext: plan.milesUntilNext,
                    progress: gaugeProgress
                )
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Odometer")
                    .font(.quicksand(.semibold, size: 18))
                    .foregroundStyle(ServicePlanPalette.textMuted)

                Button {
                    mileageDraft = currentMileage.formatted()
                    mileageError = false
                    showMileageEdit = true
                } label: {
                    HStack(alignment: .lastTextBaseline, spacing: 4) {
                        Text(currentMileage.formatted())
                            .font(.roboto(size: 24))
                            .foregroundStyle(ServicePlanPalette.textPrimary)
                            .monospacedDigit()
                        Text("mi")
                            .font(.quicksand(.medium, size: 13))
                            .foregroundStyle(ServicePlanPalette.textMuted)
                        Image(systemName: "pencil")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(ServicePlanPalette.teal)
                    }
                    .frame(height: 32)
                }
                .buttonStyle(.plain)

                if let next = nextMilestone {
                    Text("Next milestone at \(next.mileage.formatted()) mi")
                        .font(.quicksand(.regular, size: 14))
                        .foregroundStyle(ServicePlanPalette.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, nextMilestone == nil ? 20 : 24)
        .padding(.bottom, 20)
        .sheet(isPresented: $showMileageEdit) {
            OdometerEditSheet(draft: $mileageDraft, error: $mileageError, minimumMileage: minimumMileage) { value in
                withAnimation(.easeInOut(duration: 0.3)) { currentMileage = value }
                appState.updateMileage(value, for: vehicle.id)
                showMileageEdit = false
            }
        }
    }

    // MARK: - Divider

    private var dividerLine: some View {
        Rectangle()
            .fill(ServicePlanPalette.borderLight)
            .frame(height: 0.75)
            .padding(.horizontal, 20)
    }

    // MARK: - On Record Row

    private var onRecordRow: some View {
        Button {
            withAnimation(.spring(duration: 0.4, bounce: 0)) { isOnRecordExpanded.toggle() }
        } label: {
            HStack(spacing: 8) {
                Text("PREVIOUSLY RECORDED SERVICES")
                    .font(.quicksand(.medium, size: 13))
                    .foregroundStyle(ServicePlanPalette.textMuted)


                Spacer()

                Text("\(displayedServiceLogCount) service\(displayedServiceLogCount == 1 ? "" : "s")")
                    .font(.quicksand(.medium, size: 13))
                    .foregroundStyle(ServicePlanPalette.textMuted)

                Image(systemName: "chevron.down")
                    .rotationEffect(.degrees(isOnRecordExpanded ? 180 : 0))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ServicePlanPalette.textMuted)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Returns (loggedItemCount, requiredItemCount) for a milestone, from the logs that were
    /// logged for it (or, when they don't say, fall within its mileage interval).
    private func milestoneProgress(_ milestone: ServicePlanMilestone) -> (logged: Int, required: Int) {
        guard let index = milestones.firstIndex(of: milestone) else {
            return (0, milestone.dueItems.count)
        }
        let lowerBound = index == 0 ? 0 : milestones[index - 1].mileage
        let upperBound = milestone.mileage
        let visitLogs = serviceLogs.filter { log in
            if let scheduled = log.scheduledMileage { return scheduled == milestone.mileage }
            return log.mileage > lowerBound && log.mileage <= upperBound
        }
        return (ServiceStatus.servicedCount(milestone, logs: visitLogs), milestone.dueItems.count)
    }

    // MARK: - Main Scrollable Content

    private var mainContent: some View {
        VStack(alignment: .leading, spacing: 0) {

            // Completed milestones — inline list, controlled by On Record header toggle
            if !plan.completedMilestones.isEmpty && isOnRecordExpanded {
                VStack(spacing: 0) {
                    ForEach(Array(plan.completedMilestones.enumerated()), id: \.element.id) { index, milestone in
                        let progress = milestoneProgress(milestone)
                        CompletedMilestoneRow(
                            milestone: milestone,
                            loggedCount: progress.logged,
                            requiredCount: progress.required
                        )
                        if index < plan.completedMilestones.count - 1 {
                            Rectangle()
                                .fill(Color.black.opacity(0.15))
                                .frame(height: 0.37)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 16)
                // Fade in after the space opens, fade out quickly before it closes, so the
                // list never slides over the card below it.
                .transition(.asymmetric(
                    insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.12)),
                    removal: .opacity.animation(.easeIn(duration: 0.12))
                ))
            }

            // Next milestone or newly logged completed service
            if let completedService {
                completedServiceCard(completedService)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 32)
            } else if let milestone = nextMilestone {
                nextMilestoneCard(milestone)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
            }

            if !timeBasedServices.isEmpty {
                timeBasedSection
            }

            if !dashboardServices.isEmpty {
                DashboardServicesSection(services: dashboardServices)
            }

            if !unknownServices.isEmpty {
                ServicesWithoutMileage(
                    title: "WE'RE NOT SURE",
                    detail: "We couldn't confirm a mileage for these. Check your owner's manual or ask your shop.",
                    names: unknownServices
                )
            }

            // Upcoming section
            if !compactUpcoming.isEmpty {
                upcomingSection
            }

            // Footer
            sourceFooter
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 40)
        }
    }

    // MARK: - Next Milestone Card

    @ViewBuilder
    private func nextMilestoneCard(_ milestone: ServicePlanMilestone) -> some View {
        ZStack(alignment: .topLeading) {
            // Card content
            VStack(alignment: .leading, spacing: 0) {

                // Header row: placeholder for ribbon spacing
                HStack(alignment: .bottom, spacing: 0) {
                    Spacer()
                        .frame(width: 28)

                    // "Next service" · distance — spread across remaining width
                    HStack(spacing: 0) {
                        Text("NEXT SERVICE")
                            .font(.quicksand(.medium, size: 15))
                            .foregroundStyle(ServicePlanPalette.teal)
                        Spacer()
                        Text("\(plan.milesUntilNext.formatted()) mi away")
                            .font(.quicksand(.regular, size: 13))
                            .foregroundStyle(ServicePlanPalette.textMuted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.leading, 12)
                }
                .padding(.bottom, 16)

                // Mileage headline + unit
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text(milestone.mileage.formatted())
                        .font(.roboto(size: 24))
                        .foregroundStyle(ServicePlanPalette.textPrimary)
                        .monospacedDigit()

                    Text("mi")
                        .font(.quicksand(.regular, size: 14))
                        .foregroundStyle(ServicePlanPalette.textSecondary)
                }
                .frame(height: 32)
                .padding(.bottom, 8)

                // Summary line
                Text(summaryText(milestone))
                    .font(.quicksand(.regular, size: 14))
                    .foregroundStyle(ServicePlanPalette.textSecondary)
                    .padding(.bottom, 14)

                // Services needed only in some cases, e.g. a different oil last time
                ForEach(milestone.conditionals) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 12))
                            .foregroundStyle(ServicePlanPalette.teal)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Replace \(item.name.prefix(1).lowercased() + item.name.dropFirst())")
                                .font(.quicksand(.medium, size: 13))
                                .foregroundStyle(ServicePlanPalette.textPrimary)
                            if let note = item.note { ServiceItemNote(text: note) }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .padding(.bottom, 14)
                }

                // Replacement item chips
                if !milestone.replacements.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(milestone.replacements) { item in
                                ReplacementChip(item: item)
                            }
                        }
                    }
                    .padding(.bottom, 16)
                }

                // Log this service button
                LogServiceButton {
                    showLogSheet = true
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 20)
            .background(ServicePlanPalette.cardBg)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Color.black.opacity(0.06), lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(0.08), radius: 28, y: 12)

            // Ribbon icon — positioned at top-left, bleeding above card
            Image("ribbon-icon")
                .resizable()
                .scaledToFit()
                .padding(EdgeInsets(top: 3, leading: 9, bottom: 6, trailing: 9))
                .frame(width: 28, height: 36)
                .background(ServicePlanPalette.textPrimary)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .shadow(color: .black.opacity(0.10), radius: 2, y: 1)
                .offset(x: 20, y: -3.24)
                .zIndex(1)
        }
        .sheet(isPresented: $showLogSheet) {
            if let milestone = nextMilestone {
                LogMilestoneSheet(milestone: milestone, vehicle: vehicle) { logs, itemNames in
                    // One log per item; they share date, shop and mileage.
                    logs.forEach(appState.addServiceLog)
                    guard let first = logs.first else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        completedService = CompletedServiceCardState(
                            scheduledMileage: milestone.mileage,
                            serviceMileage: first.mileage,
                            date: first.date,
                            // The names come in the same order as the logs.
                            items: zip(itemNames, logs).map {
                                .init(name: $0, isServiced: $1.notes != ServiceLog.notCheckedNote)
                            }
                        )
                        showCompletedItems = true
                        showTimingTooltip = false
                    }
                }
            }
        }
    }

    // MARK: - Completed Service Card

    private func completedServiceCard(_ completed: CompletedServiceCardState) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                Text("COMPLETED")
                    .font(.quicksand(.medium, size: 14))
                    .tracking(2)
                    .foregroundStyle(ServicePlanPalette.textSecondary)
                    .padding(.leading, 39)
                    .frame(height: 15, alignment: .leading)
                    .padding(.top, -3)
                    .padding(.bottom, 8)

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(completed.scheduledMileage.formatted())
                        .font(.quicksand(.semibold, size: 24))
                        .foregroundStyle(ServicePlanPalette.textPrimary)
                        .monospacedDigit()

                    Text("mi")
                        .font(.quicksand(.regular, size: 12))
                        .foregroundStyle(ServicePlanPalette.textSecondary)
                }
                .frame(height: 36, alignment: .leading)
                .padding(.bottom, 9)

                completedTimingLine(completed)
                    .zIndex(2)
                    .padding(.bottom, 14)

                DashedRule()
                    .stroke(Color.theme.borderStrong, style: StrokeStyle(lineWidth: 0.75, dash: [2, 3]))
                    .frame(height: 0.75)
                    .padding(.trailing, 12)
                    .padding(.bottom, 4)

                completedItemsSection(completed)
                    .padding(.bottom, 28)

                Button {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        completedService = nil
                        showTimingTooltip = false
                    }
                } label: {
                    Text("Dismiss & view next service")
                        .font(.quicksand(.semibold, size: 11))
                        .tracking(0.275)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36.5)
                        .background(ServicePlanPalette.textPrimary)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20.74)
            .padding(.top, 20.49)
            .padding(.bottom, 20)
            .frame(width: 354.09836, alignment: .topLeading)
            .background(ServicePlanPalette.cardBg)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.08), radius: 14, x: 0, y: 12)
            .shadow(color: .black.opacity(0.04), radius: 0, x: 0, y: 1)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .inset(by: 0.37)
                    .stroke(.black.opacity(0.06), lineWidth: 0.74922)
            )

            completedRibbon
                .offset(x: 20, y: -3.24)
                .zIndex(1)
        }
    }

    private var completedRibbon: some View {
        HStack(alignment: .bottom, spacing: 0) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 17.39, height: 17.74)
        }
        .padding(EdgeInsets(top: 0, leading: 8.99, bottom: 5.99, trailing: 9))
        .frame(width: 27.99, height: 36)
        .background(ServicePlanPalette.teal)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .shadow(color: Color.black.opacity(0.10), radius: 2, y: 1)
    }

    private func completedItemsSection(_ completed: CompletedServiceCardState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showCompletedItems.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ServicePlanPalette.textMuted)
                        .frame(width: 12, height: 12)

                    let count = completed.items.count
                    let serviced = completed.items.filter(\.isServiced).count
                    Text("\(Text("\(serviced)").foregroundStyle(ServicePlanPalette.textPrimary))\(Text(" of ").foregroundStyle(ServicePlanPalette.textMuted))\(Text("\(count) items serviced").foregroundStyle(ServicePlanPalette.textSecondary))")
                        .font(.quicksand(.medium, size: 12))

                    Spacer()

                    Text(showCompletedItems ? "Hide" : "Show")
                        .font(.quicksand(.medium, size: 11))
                        .foregroundStyle(ServicePlanPalette.textMuted)
                        .frame(width: 40, height: 17, alignment: .trailing)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(width: 312.61, height: 32.5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showCompletedItems {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(completed.items.enumerated()), id: \.offset) { _, item in
                        completedItemRow(item)
                    }
                }
                .frame(width: 312.61, alignment: .leading)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(width: 312.61, alignment: .leading)
    }

    private func completedItemRow(_ item: CompletedServiceCardState.Item) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.isServiced ? "checkmark" : "minus")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(ServicePlanPalette.textMuted)
                .frame(width: 10.99, height: 10.99)

            Text(item.isServiced ? item.name : "\(item.name) · Not checked")
                .font(.quicksand(.regular, size: 12))
                .foregroundStyle(ServicePlanPalette.textSecondary)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .frame(height: 24)
    }

    /// "Done early at 29,950 mi · Apr 25, 2026 ⓘ". The ⓘ opens a tooltip
    /// saying how far off the mark the service was and where intervals restart.
    private func completedTimingLine(_ completed: CompletedServiceCardState) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { showTimingTooltip.toggle() }
        } label: {
            HStack(spacing: 6) {
                let lead = "\(completionTimingLabel(completed)) at \(completed.serviceMileage.formatted()) mi · "
                let date = completed.date.formatted(.dateTime.month(.abbreviated).day().year())
                Text("\(Text(lead).font(.quicksand(.semibold, size: 14)))\(Text(date).font(.quicksand(.regular, size: 14)))")
                    .foregroundStyle(ServicePlanPalette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Image(systemName: "info.circle")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(ServicePlanPalette.textSecondary)
                    .frame(width: 20, height: 22)
            }
            .frame(height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(completedSecondaryText(completed))
        .overlay(alignment: .topLeading) {
            if showTimingTooltip {
                timingTooltip(completedSecondaryText(completed))
                    .offset(y: 28)
                    .transition(.opacity)
            }
        }
    }

    private func timingTooltip(_ text: String) -> some View {
        Text(text)
            .font(.quicksand(.regular, size: 12))
            .lineSpacing(3)
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(width: 268, alignment: .leading)
            .background(Color(red: 0x25 / 255, green: 0x2E / 255, blue: 0x3B / 255),
                        in: RoundedRectangle(cornerRadius: 6))
            .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            .onTapGesture {
                withAnimation(.easeOut(duration: 0.15)) { showTimingTooltip = false }
            }
    }

    private func completedSecondaryText(_ completed: CompletedServiceCardState) -> String {
        let delta = abs(completed.scheduledMileage - completed.serviceMileage)
        let scheduled = completed.scheduledMileage.formatted()
        let actual = completed.serviceMileage.formatted()

        if delta == 0 {
            return "Completed at the \(scheduled) mi mark — next intervals reset from \(actual)."
        } else if completed.serviceMileage < completed.scheduledMileage {
            return "\(delta.formatted()) mi before the \(scheduled) mi mark — next intervals reset from \(actual)."
        } else {
            return "\(delta.formatted()) mi after the \(scheduled) mi mark — next intervals reset from \(actual)."
        }
    }

    private func completionTimingLabel(_ completed: CompletedServiceCardState) -> String {
        if completed.serviceMileage < completed.scheduledMileage {
            return "Done early"
        } else if completed.serviceMileage > completed.scheduledMileage {
            return "Done late"
        } else {
            return "Done on time"
        }
    }

    private func summaryText(_ milestone: ServicePlanMilestone) -> String {
        let r = milestone.replacements.count
        let i = milestone.inspections.count
        let rStr = "\(r) replacement\(r == 1 ? "" : "s")"
        let iStr = "\(i) inspection\(i == 1 ? "" : "s")"
        return "\(rStr) and \(iStr)."
    }

    // MARK: - Based on Time

    private var timeBasedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("BASED ON TIME")
                .font(.quicksand(.regular, size: 15))
                .foregroundStyle(ServicePlanPalette.textMuted)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                ForEach(timeBasedServices) { service in
                    TimeBasedServiceRow(
                        service: service,
                        make: vehicle.make,
                        lastDone: lastDone(service)
                    ) {
                        timeBasedVisit = ServicePlanMilestone(
                            mileage: currentMileage,
                            items: [ServicePlanItem(name: service.name, action: service.action, category: service.category)]
                        )
                    }
                }
            }
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(ServicePlanPalette.borderLight)
                    .frame(height: 0.75)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
        .sheet(item: $timeBasedVisit) { visit in
            LogMilestoneSheet(milestone: visit, vehicle: vehicle, title: visit.items.first?.name) { logs, _ in
                logs.forEach(appState.addServiceLog)
            }
        }
    }

    /// When the owner last logged this service. Estimates from the add-car questions don't count.
    private func lastDone(_ service: TimeBasedService) -> Date? {
        let name = service.name.lowercased()
        return serviceLogs
            .filter { !$0.isBaselineEstimate && $0.name.lowercased().contains(name) }
            .map(\.date)
            .max()
    }

    // MARK: - Upcoming Section

    private var upcomingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("UPCOMING")
                .font(.quicksand(.regular, size: 15))
                .foregroundStyle(ServicePlanPalette.textMuted)

            VStack(spacing: 0) {
                ForEach(compactUpcoming) { milestone in
                    CompactMilestoneRow(
                        milestone: milestone,
                        showsDivider: milestone.id != compactUpcoming.last?.id
                    )
                }
            }
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(ServicePlanPalette.borderLight)
                    .frame(height: 0.75)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
    }

    // MARK: - Source Footer

    private var footerText: String {
        if sources.contains(where: { $0.type == "none" }) {
            return "We checked the carmaker's guides and dealer sites. Please check your owner's manual for the other services."
        }
        if sources.contains(where: { $0.type == "neighbor_year" }) {
            return "We couldn't find the \(String(vehicle.year)) guide, so this plan uses the closest year."
        }
        if sources.contains(where: { $0.type == "dealer" && $0.label != nil }) {
            return "We couldn't find a guide from \(vehicle.make), so these mileages come from dealer and repair sites that agree."
        }
        if usesDealerMileages {
            // Only Honda and Acura get these mileages, and Maintenance Minder is their name for the reminder.
            return "Your \(vehicle.make) lets you know when it needs service through Maintenance Minder. We include estimated mileages to help you plan ahead, but your dashboard reminders take priority."
        }
        if usesTypicalIntervals {
            return "Based on manufacturer recommendations. Your car uses a dashboard maintenance reminder instead of fixed mileages for some services, so those are shown at typical intervals."
        }
        if usesTypicalOil {
            return "Based on manufacturer recommendations, except the oil change, which is a typical mileage."
        }
        return "Based on manufacturer recommendations."
    }

    private var sourceFooter: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
                .font(.system(size: 13))
                .foregroundStyle(ServicePlanPalette.textMuted)

            if sources.isEmpty {
                // No citations saved for this vehicle (analysis failed, model gave none,
                // or the vehicle predates source capture). Don't claim a specific
                // interval here — it may not match the schedule shown above.
                Text("Source — Typical manufacturer intervals. We couldn't link a source for your exact vehicle yet.")
                    .font(.quicksand(.medium, size: 12))
                    .foregroundStyle(ServicePlanPalette.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(footerText)
                        .font(.quicksand(.medium, size: 12))
                        .foregroundStyle(ServicePlanPalette.textMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(sources.filter { !$0.name.isEmpty }) { source in
                        SourceLinkRow(source: source)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 8)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(ServicePlanPalette.borderLight)
                .frame(height: 0.75)
        }
    }
}

private struct SourceLinkRow: View {
    let source: OEMScheduleSource

    var body: some View {
        if let url = source.linkURL {
            Link(destination: url) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "link")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(ServicePlanPalette.teal)
                        .frame(width: 12, alignment: .center)

                    Text(source.name)
                        .font(.quicksand(.medium, size: 13))
                        .foregroundStyle(ServicePlanPalette.teal)
                        .underline()
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "link")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(ServicePlanPalette.textMuted)
                    .frame(width: 12, alignment: .center)

                Text(source.name)
                    .font(.quicksand(.medium, size: 13))
                    .foregroundStyle(ServicePlanPalette.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Preview

#Preview("Service Logbook — 2024 Audi A4") {
    let vehicle = Vehicle(
        id: UUID(),
        year: 2024,
        make: "Audi",
        model: "A4",
        trim: "Premium",
        mileage: 32_500,
        color: "Glacier White",
        vin: nil,
        healthScore: 88,
        lastService: nil,
        nextService: nil,
        maintenanceCurrent: 0,
        maintenanceTotal: 0,
        usage: ["Daily commuter"],
        conditions: []
    )
    let sources: [OEMScheduleSource] = [
        OEMScheduleSource(
            type: "official",
            name: "2024 Audi A4 Warranty & Maintenance Guide",
            url: "https://www.audiusa.com/us/web/en/owners/maintenance.html"
        )
    ]
    return ServicePlanView(
        vehicle: vehicle,
        oemItems: ServicePlanBuilder.demoItems,
        sources: sources,
        serviceLogCount: 6
    )
    .environment(AppState())
}

// MARK: - Odometer Edit Sheet

/// A part to replace. When its mileage is an estimate, an ⓘ opens the usual range.
private struct ReplacementChip: View {
    let item: ServicePlanItem
    @State private var showInterval = false

    var body: some View {
        if let interval = item.typicalIntervalText {
            Button { showInterval = true } label: { chip(hasInfo: true) }
                .buttonStyle(.plain)
                .accessibilityHint(interval)
                .popover(isPresented: $showInterval) {
                    Text(interval)
                        .font(.quicksand(.medium, size: 13))
                        .foregroundStyle(ServicePlanPalette.textPrimary)
                        .fixedSize()
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .presentationCompactAdaptation(.popover)
                        .presentationBackground(ServicePlanPalette.cardBg) // the default lets the card's text show through
                }
        } else {
            chip(hasInfo: false)
        }
    }

    private func chip(hasInfo: Bool) -> some View {
        HStack(spacing: 6) {
            Text(item.name)
                .font(.quicksand(.regular, size: 13))
            if hasInfo {
                Image(systemName: "info.circle")
                    .font(.system(size: 12))
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(ServicePlanPalette.tealDeep)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(ServicePlanPalette.bg)
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(ServicePlanPalette.chipSage, lineWidth: 0.5))
    }
}

/// Honda and Acura: one quiet line under the car's name. The rest is in the sheet it opens.
private struct MaintenanceMinderNote: View {
    let make: String
    let sources: [OEMScheduleSource]
    @State private var showDetails = false

    var body: some View {
        Button { showDetails = true } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.system(size: 12))
                    .accessibilityHidden(true)
                Text("\(make) uses Maintenance Minder, so most service mileages are estimates. \(Text("Learn more").fontWeight(.semibold).foregroundStyle(ServicePlanPalette.teal))")
                    .font(.quicksand(.medium, size: 13))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(ServicePlanPalette.textMuted)
            .padding(.top, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showDetails) { MaintenanceMinderSheet(make: make, sources: sources) }
    }
}

private struct MaintenanceMinderSheet: View {
    let make: String
    let sources: [OEMScheduleSource]
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 320

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 0) {
                    Text("How \(make) schedules maintenance")
                        .font(.quicksand(.medium, size: 20))
                        .foregroundStyle(ServicePlanPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8) // narrower phones
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ServicePlanPalette.textMuted)
                            .frame(width: 32, height: 32)
                            .background(ServicePlanPalette.neutralChipBg)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
                Text("\(make) uses Maintenance Minder, a built-in system that monitors your driving conditions and alerts you on your dashboard when service is due.")
                VStack(alignment: .leading, spacing: 8) {
                    Image(make.lowercased() == "acura" ? "maintenance-minder-acura" : "maintenance-minder-honda")
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .accessibilityLabel("Dashboard showing a wrench, a service due soon message, and maintenance codes")
                    Text("Example of a Maintenance Minder reminder. Your dashboard may look different.")
                        .font(.quicksand(.medium, size: 12))
                }
                Text("Because of this, \(make)’s maintenance guide doesn’t specify fixed mileage intervals for most services.")
                Text("To help you plan ahead, Reevvv provides mileage estimates based on common dealership recommendations.")
                Text("Your dashboard reminders take priority over these estimates.")
                    .font(.quicksand(.bold, size: 15))
                ForEach(sources.filter { !$0.name.isEmpty }) { SourceLinkRow(source: $0) }
            }
            .font(.quicksand(.medium, size: 15))
            .foregroundStyle(ServicePlanPalette.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(.white)
    }
}

/// Owns its keyboard focus, so focus ends with the sheet instead of lingering
/// on the Service Plan screen and flashing the keyboard back up after dismissal.
private struct OdometerEditSheet: View {
    @Binding var draft: String
    @Binding var error: Bool
    let minimumMileage: Int
    let onSave: (Int) -> Void

    @FocusState private var focused: Bool
    @State private var sheetHeight: CGFloat = 220

    var body: some View {
        VStack(spacing: 20) {
            Text("Update Odometer")
                .font(.quicksand(.semibold, size: 16))
                .foregroundStyle(ServicePlanPalette.textPrimary)

            HStack(spacing: 8) {
                TextField("", text: $draft)
                    .mileageCommas($draft)
                    .font(.quicksand(.semibold, size: 24))
                    .foregroundStyle(ServicePlanPalette.textPrimary)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onChange(of: draft) { error = false }
                Text("mi")
                    .font(.quicksand(.regular, size: 18))
                    .foregroundStyle(ServicePlanPalette.textMuted)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(ServicePlanPalette.neutralChipBg)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            if error {
                Text("Mileage can only go up (min \(minimumMileage.formatted()) mi)")
                    .font(.quicksand(.regular, size: 13))
                    .foregroundStyle(Color.agDestructive)
            }

            Button {
                guard let value = Int(draft.filter { $0.isNumber }),
                      value >= minimumMileage else {
                    error = true
                    return
                }
                // Drop focus before closing so the keyboard can't flash back up.
                focused = false
                onSave(value)
            } label: {
                Text("Save")
                    .font(.quicksand(.semibold, size: 14))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(ServicePlanPalette.textPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 16)
        .keyboardDoneBar { focused = false }
        // Size the sheet to its content so there's no empty space under Save.
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sheetHeight = $0 }
        .presentationDetents([.height(sheetHeight)])
        // No auto-focus on open: focusing while the sheet is still presenting makes
        // iOS replay the keyboard as the sheet closes (a quick keyboard flash).
        .onDisappear { focused = false }
    }
}

/// A horizontal line for the completed card's dashed divider.
private struct DashedRule: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}
