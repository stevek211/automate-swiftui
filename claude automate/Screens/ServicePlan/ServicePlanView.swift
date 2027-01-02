import SwiftUI

private struct CompletedServiceCardState: Equatable {
    let scheduledMileage: Int
    let serviceMileage: Int
    let date: Date
    let items: [Item]
    let receipt: ServiceReceipt?

    struct Item: Equatable {
        let name: String
        /// False for an inspection left at "Not checked".
        let isServiced: Bool
    }
}

struct ServicePlanView: View {
    let vehicle: Vehicle
    let sources: [OEMScheduleSource]
    /// Logged services for this vehicle — used to compute per-milestone progress.
    var serviceLogs: [ServiceLog] = []
    /// Logging a visit offers its receipt, instead of listing what was done.
    var showsReceiptAfterLogging = false

    private let plan: LogbookSchedule
    private let minimumMileage: Int
    private var timedEntries: [OEMScheduleItemInput] = []
    /// Some intervals are typical estimates because the manufacturer publishes no
    /// fixed mileage (Maintenance Minder / oil-life-monitor cars).
    private var usesTypicalIntervals = false
    /// No source gives this car's oil mileage, so a typical one is shown (see CarScheduleService).
    private var usesTypicalOil = false
    /// The carmaker leaves timing to the dashboard, so some mileages are what dealers usually say.
    private var usesDealerMileages = false
    /// We found no guide from the carmaker, so the mileages come from dealer and repair sites.
    private var usesDealerSites: Bool { sources.contains { $0.type == "dealer" && $0.label != nil } }
    /// Services the guide schedules only by time, so they have no place on the mileage timeline.
    private var timeBasedServices: [TimeBasedService] = []
    /// Services the car's dashboard decides, and ones we couldn't settle. No mileage is shown for either.
    private var dashboardServices: [DashboardService] = []
    private var unknownServices: [String] = []
    /// Ones the guide describes without a mileage or time: "Each time you add fuel".
    private var describedServices: [DashboardService] = []

    @Environment(AppState.self) private var appState
    @State private var currentMileage: Int
    @State private var showMileageEdit = false
    @State private var showLogSheet = false
    /// The time-based service being logged, wrapped as a visit for the log sheet.
    @State private var timeBasedVisit: ServicePlanMilestone?
    /// An earlier visit with no record, being logged after the fact.
    @State private var pastVisit: ServicePlanMilestone?
    @State private var mileageDraft: String = ""
    @State private var mileageError = false
    @State private var completedService: CompletedServiceCardState?
    @State private var showCompletedItems = true
    @State private var openReceipt: ServiceReceipt?
    /// The "How timing affects your schedule" note on the logged card.
    @State private var showTimingNote = false
    @State private var isOnRecordExpanded = false
    @Environment(\.dismiss) private var dismiss

    init(vehicle: Vehicle, plan: ServicePlan, sources: [OEMScheduleSource] = [], serviceLogs: [ServiceLog] = []) {
        self.vehicle = vehicle
        self.sources = sources
        self.serviceLogs = serviceLogs
        self.plan = LogbookSchedule(plan: plan, entries: [], vehicle: vehicle, logs: serviceLogs)
        self.minimumMileage = plan.currentMileage
        self._currentMileage = State(initialValue: plan.currentMileage)
    }

    init(vehicle: Vehicle, oemItems: [OEMScheduleItemInput], sources: [OEMScheduleSource] = [], severeDuty: Bool = false, serviceLogs: [ServiceLog] = [], showsReceiptAfterLogging: Bool = false) {
        // The same services Home judges the car by.
        let applies = severeDuty ? oemItems : LogbookSchedule.entries(for: vehicle, in: oemItems)
        self.vehicle = vehicle
        self.sources = sources
        self.serviceLogs = serviceLogs
        self.plan = LogbookSchedule(vehicle: vehicle, entries: applies, logs: serviceLogs)
        self.timedEntries = applies.filter { ($0.intervalMonths ?? 0) > 0 }
        self.minimumMileage = vehicle.mileage
        self.showsReceiptAfterLogging = showsReceiptAfterLogging
        self.usesTypicalIntervals = applies.contains { $0.usesTypicalInterval }
        self.usesTypicalOil = oemItems.contains { $0.category == "oil" && $0.note?.hasPrefix("Typical mileage") == true }
        self.usesDealerMileages = oemItems.contains { $0.typicalMileageNote != nil }
        self.timeBasedServices = applies.compactMap { item in
            guard let interval = item.timeIntervalText, item.conditional != true || item.fromGuide == true else { return nil }
            return TimeBasedService(
                name: item.name, action: item.action, category: item.category, interval: interval,
                note: item.fromGuide == true ? item.note : nil
            )
        }
        self.dashboardServices = applies.filter { $0.timing == .dashboard && !$0.isTimeOnly }.map { DashboardService($0) }
        self.describedServices = applies.filter { $0.timing == .unknown && $0.when != nil }.map { DashboardService($0) }
        self.unknownServices = applies.filter { $0.timing == .unknown && $0.when == nil }.map(\.name)
        self._currentMileage = State(initialValue: vehicle.mileage)
    }

    private var nextMilestone: ServicePlanMilestone? {
        plan.upcomingMilestones.first
    }

    private var compactUpcoming: [ServicePlanMilestone] {
        Array(plan.upcomingMilestones.dropFirst())
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                navBar
                vehicleHeader
                if !usesDealerSites, let label = sources.compactMap(\.label).first {
                    ScheduleLabelBanner(label: label)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 20)
                }
                mainContent
            }
        }
        .appBackground()
        .toolbar(.hidden, for: .navigationBar)
        .ignoresSafeArea(edges: .bottom)
        .swipeBack { dismiss() }
        .navigationDestination(item: $openReceipt) { receipt in
            ServiceReceiptView(receipt: receipt, vehicle: vehicle, onViewPlan: { openReceipt = nil })
        }
        // Coming back from the new receipt moves on to the next service. The receipt stays
        // under Previous services.
        .onChange(of: openReceipt) { old, new in
            guard new == nil, let old, old == completedService?.receipt else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                completedService = nil
                showTimingNote = false
            }
        }
        // Logging a service can raise the saved odometer.
        .onChange(of: vehicle.mileage) { _, saved in
            withAnimation(.easeInOut(duration: 0.25)) { currentMileage = max(currentMileage, saved) }
        }
    }

    private var navBar: some View {
        ZStack {
            // Centered title
            Text("Service Logbook")
                .font(.quicksand(.regular, size: 18))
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
            Text(vehicle.fullDisplayName)
                .font(.quicksand(.bold, size: 20))
                .foregroundStyle(ServicePlanPalette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if let engine = vehicle.engine, !engine.isEmpty {
                Text(engine).font(.quicksand(.medium, size: 14)).foregroundStyle(ServicePlanPalette.textMuted)
            }
            TimelineView(.everyMinute) { _ in
                odometerLine
                ForEach(timedEntries.filter { ServiceStatus.timeDue($0, logs: serviceLogs) }, id: \.self) { entry in
                    Label("\(entry.name) due by time", systemImage: "calendar")
                        .font(.quicksand(.semibold, size: 15))
                        .foregroundStyle(ServicePlanPalette.rotateText)
                        .padding(.top, 8)
                }
            }
            if usesDealerSites {
                ScheduleNote(
                    message: "We couldn’t find \(vehicle.make)’s guide for this car, so these mileages are estimates.",
                    title: "Where these mileages come from", sources: sources
                ) { DealerMileagesDetails(vehicle: vehicle, usesTypicalOil: usesTypicalOil) }
            } else if usesDealerMileages {
                ScheduleNote(
                    message: "\(vehicle.make) uses Maintenance Minder, so most service mileages are estimates.",
                    title: "How \(vehicle.make) schedules maintenance", sources: sources
                ) { MaintenanceMinderDetails(make: vehicle.make) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    private var gauge: MileageGauge? {
        guard !usesDealerSites, let next = nextMilestone,
              next.dueItems.contains(where: { !$0.estimatedMileage }) else { return nil }
        return MileageGauge(current: currentMileage, start: plan.intervalStart,
                            target: next.mileage, age: vehicle.daysSinceMileageUpdate())
    }

    private var odometerLine: some View {
        Button {
            mileageDraft = currentMileage.formatted()
            mileageError = false
            showMileageEdit = true
        } label: {
            MileageHeader(gauge: gauge, mileage: currentMileage, timestamp: vehicle.logbookTimestamp)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Updates your mileage")
        .sheet(isPresented: $showMileageEdit) {
            OdometerEditSheet(draft: $mileageDraft, error: $mileageError, minimumMileage: minimumMileage) { value in
                withAnimation(.easeInOut(duration: 0.3)) { currentMileage = value }
                appState.updateMileage(value, for: vehicle.id)
                AnalyticsService.shared.track(.mileageUpdated(how: .servicePlan))
                showMileageEdit = false
            }
        }
    }

    // MARK: - On Record Row

    /// Counts earlier visits, not single services: "1 logged", or "1 of 2 logged" while open.
    private var previousVisitsLabel: String {
        let visits = plan.completedMilestones
        let logged = visits.filter { milestoneProgress($0).hasRecord }.count
        if logged == 0 { return "No record" }
        return isOnRecordExpanded ? "\(logged) of \(visits.count) logged" : "\(logged) logged"
    }

    private var onRecordRow: some View {
        Button {
            withAnimation(.spring(duration: 0.4, bounce: 0)) { isOnRecordExpanded.toggle() }
        } label: {
            HStack(spacing: 8) {
                LogbookSectionTitle("PREVIOUS SERVICES")

                Spacer()

                Text(previousVisitsLabel)
                    .font(.quicksand(.medium, size: 13))
                    .foregroundStyle(ServicePlanPalette.textMuted)

                Image(icon: "chevron.down")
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

    /// Items done and due for a milestone, from the services logged for it (or, when they don't
    /// say, within its mileage interval). `hasRecord` is false when nothing was logged for it,
    /// e.g. visits from before the owner joined. Answers from the add-car questions don't count.
    private func milestoneProgress(_ milestone: ServicePlanMilestone) -> (visit: ServicePlanMilestone, done: Set<UUID>, required: Int, hasRecord: Bool, logs: [ServiceLog]) {
        let visitLogs = plan.records[milestone.mileage] ?? []
        let visit = ServiceStatus.asLogged(milestone, logs: visitLogs)
        let done = Set(ServiceStatus.servicedItems(visit, logs: visitLogs).map(\.id))
        // A visit logged with every inspection left at "Not checked" is still on record.
        let hasRecord = !done.isEmpty || visitLogs.contains { $0.scheduledMileage == milestone.mileage }
        return (visit, done, visit.dueItems.count, hasRecord, hasRecord ? visitLogs : [])
    }

    // MARK: - Main Scrollable Content

    private var mainContent: some View {
        VStack(alignment: .leading, spacing: 0) {

            if !plan.completedMilestones.isEmpty {
                onRecordRow
            }

            // Completed milestones — inline list, controlled by On Record header toggle
            if !plan.completedMilestones.isEmpty && isOnRecordExpanded {
                VStack(spacing: 0) {
                    // Milestone ids change whenever the plan is rebuilt, which would close
                    // an open row, so rows are identified by mileage.
                    ForEach(Array(plan.completedMilestones.enumerated()), id: \.element.mileage) { index, milestone in
                        let progress = milestoneProgress(milestone)
                        CompletedMilestoneRow(
                            milestone: progress.visit,
                            doneItemIDs: progress.done,
                            requiredCount: progress.required,
                            hasRecord: progress.hasRecord,
                            cost: progress.logs.reduce(0) { $0 + $1.cost },
                            receipts: ServiceReceipt.receipts(for: progress.visit, logs: progress.logs),
                            onLog: { pastVisit = milestone },
                            onViewReceipt: { openReceipt = $0 }
                        )
                        if index < plan.completedMilestones.count - 1 {
                            Rectangle()
                                .fill(Color.black.opacity(0.15))
                                .frame(height: 0.37)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
                // Fade in after the space opens, fade out quickly before it closes, so the
                // list never slides over the card below it.
                .transition(.asymmetric(
                    insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.12)),
                    removal: .opacity.animation(.easeIn(duration: 0.12))
                ))
                .sheet(item: $pastVisit) { visit in
                    LogMilestoneSheet(milestone: visit, vehicle: vehicle) { logs, _ in
                        withAnimation(.easeInOut(duration: 0.25)) { appState.addVisit(logs, how: .servicePlan) }
                    }
                }
            }

            // Keep the updated plan visible alongside the saved receipt.
            if let completedService {
                Group {
                    if showsReceiptAfterLogging, let receipt = completedService.receipt {
                        completedReceiptCard(completedService, receipt: receipt)
                    } else {
                        completedServiceCard(completedService)
                    }
                }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 32)
            }
            if let milestone = nextMilestone {
                nextMilestoneCard(milestone)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
            }

            if !compactUpcoming.isEmpty {
                upcomingSection
            }

            if !timeBasedServices.isEmpty {
                timeBasedSection
            }

            if !dashboardServices.isEmpty {
                let hasRanges = dashboardServices.contains { $0.rangeMiles != nil }
                DashboardServicesSection(
                    title: "FOLLOW YOUR DASHBOARD",
                    detail: "Your car tells you when these are due." + (hasRanges ? " Dealers and car sites don't agree on one mileage, so we show the range they give." : ""),
                    services: dashboardServices
                )
            }

            if !describedServices.isEmpty {
                DashboardServicesSection(
                    title: "OTHER SERVICES IN YOUR GUIDE",
                    detail: "Your guide doesn't set a mileage for these.",
                    services: describedServices
                )
            }

            if !unknownServices.isEmpty {
                ServicesWithoutMileage(
                    title: "WE'RE NOT SURE",
                    detail: "We couldn't confirm a mileage for these. Check your owner's manual or ask your shop.",
                    names: unknownServices
                )
            }

            // Footer
            sourceFooter
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 40)
        }
    }

    // MARK: - Next Milestone Card

    private func nextMilestoneCard(_ milestone: ServicePlanMilestone) -> some View {
        let style = VisitStyle.nextService
        let isOverdue = milestone.mileage < currentMileage
        return VStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 0) {
                Text(isOverdue ? "OVERDUE SERVICE" : "NEXT SERVICE")
                    .font(.quicksand(.semibold, size: 14))
                    .foregroundStyle(isOverdue ? ServicePlanPalette.overdue : style.accent)
                    .frame(minHeight: 18)
                    .padding(.leading, 40)
                    .padding(.top, 17)
                    .padding(.bottom, 14)

                Text("\(milestone.mileage.formatted()) mi")
                    .font(.quicksand(.medium, size: 25))
                    .foregroundStyle(style.ink)
                    .frame(minHeight: 31)
                    .padding(.bottom, 4)

                Text(milestone.nextServiceSummary)
                    .font(.quicksand(.medium, size: 14))
                    .foregroundStyle(style.muted)
                    .frame(minHeight: 18)
                    .padding(.bottom, 8)

                VisitItemList(milestone: milestone, style: style)
                    .id(milestone.mileage)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .circular)
                    .fill(ServicePlanPalette.cardBg)
                    .shadow(color: .black.opacity(0.07), radius: 8, y: 4)
            }
            .overlay(alignment: .topLeading) {
                Image("logbook-icon-bookmark")
                    .offset(x: 18)
                    .accessibilityHidden(true)
            }

            LogServiceButton(style: style) { showLogSheet = true }
        }
        .sheet(isPresented: $showLogSheet) {
            if let milestone = nextMilestone {
                LogMilestoneSheet(milestone: milestone, vehicle: vehicle) { logs, itemNames in
                    // One log per item; they share date, shop and mileage.
                    appState.addVisit(logs, how: .servicePlan)
                    guard let first = logs.first else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        completedService = CompletedServiceCardState(
                            scheduledMileage: milestone.mileage,
                            serviceMileage: first.mileage,
                            date: first.date,
                            // The names come in the same order as the logs.
                            items: zip(itemNames, logs).map {
                                .init(name: $0, isServiced: $1.notes != ServiceLog.notCheckedNote)
                            },
                            receipt: ServiceReceipt(scheduledMileage: milestone.mileage, services: logs)
                        )
                        showCompletedItems = true
                        showTimingNote = false
                    }
                }
            }
        }
    }

    // MARK: - Completed Service Card

    /// Shown right after a visit is logged (Figma: Service logged).
    private func completedServiceCard(_ completed: CompletedServiceCardState) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("SERVICE LOGGED")
                .font(.quicksand(.medium, size: 13))
                .foregroundStyle(ServicePlanPalette.teal)
                .frame(height: 20)
                .padding(.leading, 38)

            VStack(alignment: .leading, spacing: 6) {
                Text("\(completed.scheduledMileage.formatted()) mi service")
                    .font(.roboto(size: 24))
                    .foregroundStyle(ServicePlanPalette.textPrimary)
                    .monospacedDigit()
                completedTimingLine(completed)
            }

            if showTimingNote {
                timingExplanation(completed)
                    .transition(.opacity)
            }

            Rectangle()
                .fill(ServicePlanPalette.borderLight)
                .frame(height: 1)

            completedItemsSection(completed)

            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    completedService = nil
                    showTimingNote = false
                }
            } label: {
                HStack(spacing: 10) {
                    Text("View next service")
                        .font(.quicksand(.bold, size: 16))
                    Image("servicelogged-icon-arrow-right")
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(ServicePlanPalette.textPrimary)
                .clipShape(RoundedRectangle(cornerRadius: 15))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 20)
                .fill(ServicePlanPalette.cardBg)
                .shadow(color: .black.opacity(0.08), radius: 14, y: 12)
                .shadow(color: .black.opacity(0.04), radius: 0, y: 1)
        }
        .overlay(alignment: .topLeading) {
            completedRibbon
                .offset(x: 20, y: -3)
        }
    }

    /// Shown right after a visit is logged from the vehicle's page (Figma: Completed in Service Plan).
    private func completedReceiptCard(_ completed: CompletedServiceCardState, receipt: ServiceReceipt) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(nextMilestone?.mileage == completed.scheduledMileage ? "SERVICE LOGGED" : "COMPLETED")
                .font(.quicksand(.medium, size: 14))
                .tracking(0.4)
                .foregroundStyle(ServicePlanPalette.textSecondary)
                .padding(.leading, 39)
                .padding(.bottom, 8)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(completed.scheduledMileage.formatted())
                    .font(.quicksand(.semibold, size: 24))
                    .foregroundStyle(ServicePlanPalette.textPrimary)
                Text("mi")
                    .font(.quicksand(.regular, size: 12))
                    .foregroundStyle(ServicePlanPalette.textSecondary)
            }
            .padding(.bottom, 12)

            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showTimingNote.toggle() }
            } label: {
                HStack(spacing: 6) {
                    let day = completed.date.formatted(.dateTime.month(.abbreviated).day().year())
                    let done = Text("Done \(completionTiming(completed)) at \(completed.serviceMileage.formatted()) mi · ")
                        .font(.quicksand(.semibold, size: 14))
                    Text("\(done)\(day)")
                        .font(.quicksand(.regular, size: 14))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Image(icon: "info.circle")
                        .font(.system(size: 13))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(ServicePlanPalette.textSecondary)
                // Taller tap area than the line, without moving anything.
                .padding(.vertical, 12)
                .contentShape(Rectangle())
                .padding(.vertical, -12)
            }
            .buttonStyle(.plain)
            .accessibilityHint(showTimingNote ? "Hides how timing affects your schedule" : "Shows how timing affects your schedule")
            .padding(.bottom, 14)

            if showTimingNote {
                timingExplanation(completed)
                    .padding(.bottom, 14)
                    .transition(.opacity)
            }

            Path { path in
                path.move(to: .zero)
                path.addLine(to: CGPoint(x: 1000, y: 0))
            }
            .stroke(ServicePlanPalette.borderDefault, style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
            .frame(height: 0.75)
            .clipped()
            .padding(.bottom, 18.25)
            .accessibilityHidden(true)

            Button { openReceipt = receipt } label: {
                Text("View service receipt")
                    .font(.quicksand(.semibold, size: 15))
                    .tracking(0.275)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(ServicePlanPalette.textPrimary, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.top, 17.5)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .fill(ServicePlanPalette.cardBg)
                .shadow(color: .black.opacity(0.08), radius: 14, y: 12)
                .shadow(color: .black.opacity(0.04), radius: 0, y: 1)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.black.opacity(0.06), lineWidth: 0.75)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) {
            completedRibbon
                .offset(x: 20, y: -4)
        }
    }

    /// "early", "late" or "on time".
    private func completionTiming(_ completed: CompletedServiceCardState) -> String {
        let delta = completed.serviceMileage - completed.scheduledMileage
        return delta == 0 ? "on time" : delta < 0 ? "early" : "late"
    }

    private var completedRibbon: some View {
        Image(icon: "checkmark.circle")
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(.white)
            .padding(.bottom, 6)
            .frame(width: 28, height: 36)
            .background(ServicePlanPalette.teal)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .shadow(color: .black.opacity(0.10), radius: 2, y: 1)
            .accessibilityHidden(true)
    }

    private func completedItemsSection(_ completed: CompletedServiceCardState) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showCompletedItems.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    let count = completed.items.count
                    let done = completed.items.filter(\.isServiced).count
                    Text("\(done) of \(count) item\(count == 1 ? "" : "s") completed")
                        .font(.quicksand(.bold, size: 16))
                        .foregroundStyle(ServicePlanPalette.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Text(showCompletedItems ? "Hide" : "Show")
                        .font(.quicksand(.semibold, size: 14))
                        .foregroundStyle(ServicePlanPalette.textMuted)

                    Image("servicelogged-icon-chevron-up")
                        .rotationEffect(.degrees(showCompletedItems ? 0 : 180))
                }
                .frame(height: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showCompletedItems {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(completed.items.enumerated()), id: \.offset) { _, item in
                        completedItemRow(item)
                    }
                }
                .transition(.opacity)
            }
        }
    }

    private func completedItemRow(_ item: CompletedServiceCardState.Item) -> some View {
        HStack(spacing: 10) {
            Image(item.isServiced ? "servicelogged-icon-done" : "servicelogged-icon-not-checked")
                .accessibilityHidden(true)

            Text(item.name)
                .font(.quicksand(.medium, size: 15))
                .foregroundStyle(ServicePlanPalette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if !item.isServiced {
                // No palette token matches these, so they're fixed design colors.
                Text("Not checked")
                    .font(.quicksand(.semibold, size: 13))
                    .foregroundStyle(Color(hex: "874B1C"))
                    .frame(width: 104, height: 25)
                    .background(Color(hex: "FBF0E3"), in: RoundedRectangle(cornerRadius: 9))
            }
        }
        .frame(minHeight: 33)
        .accessibilityElement(children: .combine)
    }

    /// "19,850 mi · Dec 27, 2026   150 mi early ⓘ". Tapping it shows or hides
    /// where the next intervals start.
    private func completedTimingLine(_ completed: CompletedServiceCardState) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { showTimingNote.toggle() }
        } label: {
            HStack(spacing: 8) {
                Text("\(completed.serviceMileage.formatted()) mi")
                    .font(.quicksand(.semibold, size: 15))
                    .foregroundStyle(ServicePlanPalette.textPrimary)
                Text("·  \(completed.date.formatted(.dateTime.month(.abbreviated).day().year()))")
                    .font(.quicksand(.medium, size: 14))
                    .foregroundStyle(ServicePlanPalette.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(completionTimingLabel(completed))
                    .font(.quicksand(.semibold, size: 13))
                    .foregroundStyle(ServicePlanPalette.textMuted)
                Text("i")
                    .font(.quicksand(.bold, size: 12))
                    .foregroundStyle(.white)
                    .frame(width: 16, height: 16)
                    .background(ServicePlanPalette.textMuted, in: Circle())
                    .frame(width: 24, height: 22)
                    .accessibilityHidden(true)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(height: 22)
            // Taller tap area than the 22pt line, without moving anything.
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .padding(.vertical, -8)
        }
        .buttonStyle(.plain)
        .accessibilityHint(showTimingNote ? "Hides how timing affects your schedule" : "Shows how timing affects your schedule")
    }

    private func timingExplanation(_ completed: CompletedServiceCardState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("How timing affects your schedule")
                .font(.quicksand(.bold, size: 14))
                .foregroundStyle(ServicePlanPalette.textPrimary)
            Text("Recurring services you completed start their next interval at \(completed.serviceMileage.formatted()) mi. Fixed milestones stay on the manufacturer’s schedule.")
                .font(.quicksand(.medium, size: 14))
                .foregroundStyle(ServicePlanPalette.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: "F7F6F3"), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private func completionTimingLabel(_ completed: CompletedServiceCardState) -> String {
        let delta = completed.serviceMileage - completed.scheduledMileage
        if delta == 0 { return "On time" }
        return "\(abs(delta).formatted()) mi \(completionTiming(completed))"
    }

    // MARK: - Based on Time

    private var timeBasedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            LogbookSectionTitle("BASED ON TIME")
            ShortList(timeBasedServices) { service in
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
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
        .sheet(item: $timeBasedVisit) { visit in
            LogMilestoneSheet(milestone: visit, vehicle: vehicle, title: visit.items.first?.name) { logs, _ in
                appState.addVisit(logs, how: .servicePlan)
            }
        }
    }

    /// When the owner last logged this service. Estimates from the add-car questions don't count.
    private func lastDone(_ service: TimeBasedService) -> Date? {
        let name = service.name.lowercased()
        return serviceLogs
            .filter { !$0.isBaselineEstimate && $0.notes != ServiceLog.notCheckedNote && $0.planName.lowercased().contains(name) }
            .map(\.date)
            .max()
    }

    // MARK: - Upcoming Section

    private var upcomingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            LogbookSectionTitle("UPCOMING")
            VStack(spacing: 0) {
                Rectangle()
                    .fill(ServicePlanPalette.borderLight)
                    .frame(height: 1)
                ForEach(compactUpcoming, id: \.mileage) { CompactMilestoneRow(milestone: $0) }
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
        if usesDealerSites {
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
            Image(icon: "info.circle")
                .font(.system(size: 15))
                .foregroundStyle(ServicePlanPalette.textMuted)

            if sources.isEmpty {
                // No citations saved for this vehicle (analysis failed, model gave none,
                // or the vehicle predates source capture). Don't claim a specific
                // interval here — it may not match the schedule shown above.
                Text("Source — Typical manufacturer intervals. We couldn't link a source for your exact vehicle yet.")
                    .font(.quicksand(.medium, size: 14))
                    .foregroundStyle(ServicePlanPalette.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(footerText)
                        .font(.quicksand(.medium, size: 14))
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
                    Image(icon: "link")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ServicePlanPalette.teal)
                        .frame(width: 14, alignment: .center)

                    Text(source.name)
                        .font(.quicksand(.medium, size: 15))
                        .foregroundStyle(ServicePlanPalette.teal)
                        .underline()
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .environment(\.openURL, OpenURLAction { _ in
                AnalyticsService.shared.track(.scheduleSourceOpened(type: source.type))
                return .systemAction
            })
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(icon: "link")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ServicePlanPalette.textMuted)
                    .frame(width: 14, alignment: .center)

                Text(source.name)
                    .font(.quicksand(.medium, size: 15))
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
        sources: sources
    )
    .environment(AppState())
}

// MARK: - Odometer Edit Sheet

/// When most mileages are estimates: one quiet line under the car's name. The rest is in the sheet it opens.
private struct ScheduleNote<Details: View>: View {
    let message: String
    let title: String
    let sources: [OEMScheduleSource]
    @ViewBuilder let details: Details
    @State private var showDetails = false

    var body: some View {
        Button { showDetails = true } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(icon: "info.circle")
                    .font(.system(size: 12))
                    .accessibilityHidden(true)
                Text("\(message) \(Text("Learn more").fontWeight(.semibold).foregroundStyle(ServicePlanPalette.teal))")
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
        .sheet(isPresented: $showDetails) { ScheduleNoteSheet(title: title, sources: sources) { details } }
    }
}

private struct ScheduleNoteSheet<Details: View>: View {
    let title: String
    let sources: [OEMScheduleSource]
    @ViewBuilder let details: Details
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 320

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 0) {
                    Text(title)
                        .font(.quicksand(.medium, size: 20))
                        .foregroundStyle(ServicePlanPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8) // narrower phones
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Button { dismiss() } label: {
                        Image(icon: "xmark")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ServicePlanPalette.textMuted)
                            .frame(width: 32, height: 32)
                            .background(ServicePlanPalette.neutralChipBg)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
                details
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

/// Honda and Acura leave timing to the dashboard.
private struct MaintenanceMinderDetails: View {
    let make: String

    var body: some View {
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
    }
}

/// Any car whose own guide we couldn't find.
private struct DealerMileagesDetails: View {
    let vehicle: Vehicle
    let usesTypicalOil: Bool

    var body: some View {
        Text("We couldn’t find \(vehicle.make)’s maintenance guide for the \(String(vehicle.year)) \(vehicle.model).")
        Text("To help you plan ahead, Reevvv uses mileages that dealer and repair sites agree on.\(usesTypicalOil ? " We couldn’t confirm one for the oil change, so that one is a typical mileage." : "")")
        Text("Your owner’s manual takes priority over these estimates.")
            .font(.quicksand(.bold, size: 15))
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
            Text("Update mileage")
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
