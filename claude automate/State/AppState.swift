import SwiftUI

@Observable
class AppState {
    // MARK: - Data Mode

    /// When true, the app shows demo sample data. When false (default), all user
    /// data arrays start empty — only data the user has personally added is shown.
    /// Demo mode is explicitly opt-in (e.g. from an empty garage "Explore demo" button).
    var isDemo: Bool = false {
        didSet {
            AnalyticsService.shared.isPaused = isDemo
            if isDemo {
                loadDemoData()
            } else {
                clearDemoData()
            }
        }
    }

    // MARK: - Active User

    /// The currently authenticated user's ID. All persistence is scoped to this.
    /// nil means no user is logged in — all user data arrays are empty.
    private(set) var activeUserId: UUID? = nil

    // Onboarding — scoped to user
    var hasCompletedOnboarding: Bool {
        get {
            guard let uid = activeUserId else { return false }
            return Self.hasCompletedOnboarding(uid)
        }
        set {
            guard let uid = activeUserId else { return }
            UserDefaults.standard.set(newValue, forKey: "hasCompletedOnboarding_\(uid.uuidString)")
        }
    }
    /// Also works before `configure(for:)` has loaded the account.
    static func hasCompletedOnboarding(_ userId: UUID) -> Bool {
        UserDefaults.standard.bool(forKey: "hasCompletedOnboarding_\(userId.uuidString)")
    }
    var showOnboarding = false

    /// Whether receipts may be sent to OpenAI to be read. nil until this person has been asked.
    var sendsReceiptsToOpenAI: Bool? {
        didSet {
            guard let uid = activeUserId, sendsReceiptsToOpenAI != oldValue else { return }
            UserDefaults.standard.set(sendsReceiptsToOpenAI, forKey: "sendsReceiptsToOpenAI_\(uid.uuidString)")
        }
    }

    /// Receipts a free account can scan before it needs Reevvv Plus.
    static let freeScanLimit = 3

    /// Receipts this person has scanned and got details from. Kept on this phone only, so reinstalling resets it.
    private(set) var receiptScansUsed = 0 {
        didSet {
            guard let uid = activeUserId, receiptScansUsed != oldValue else { return }
            UserDefaults.standard.set(receiptScansUsed, forKey: "receiptScansUsed_\(uid.uuidString)")
        }
    }

    var freeScansLeft: Int { max(0, Self.freeScanLimit - receiptScansUsed) }

    /// Call when a receipt was read. One that couldn't be read doesn't cost a scan.
    func countReceiptScan() { receiptScansUsed += 1 }

    /// The server only reads receipts for people with a real login. Everyone else's are read on the phone.
    var canSendReceiptsToOpenAI: Bool {
        #if DEBUG
        if EdgeFunctions.debugReceiptServer != nil { return true }
        #endif
        return activeUserId != nil && SupabaseManager.signedInUserId == activeUserId
    }

    // MARK: - User Data (starts EMPTY for new users)

    // Vehicles
    var vehicles: [Vehicle] = [] {
        didSet {
            if !isDemo && activeUserId != nil { persistVehicles() }
            // Keep each car's "update your odometer" reminder 28 days after its latest reading.
            if shouldScheduleMileageReminders { MileageReminderScheduler.reschedule(for: vehicles) }
        }
    }

    private var shouldScheduleMileageReminders: Bool {
        #if DEBUG
        if MileageReminder.debugReminderSeconds != nil { return true }
        #endif
        return !isDemo && activeUserId != nil
    }
    var selectedVehicleId: UUID? = nil {
        didSet {
            guard let uid = activeUserId else { return }
            UserDefaults.standard.set(selectedVehicleId?.uuidString, forKey: "selectedVehicleId_\(uid.uuidString)")
        }
    }

    var selectedVehicle: Vehicle? {
        vehicles.first { $0.id == selectedVehicleId }
    }

    // Service Logs
    var serviceLogs: [ServiceLog] = [] {
        didSet {
            if !isDemo && activeUserId != nil { persistServiceLogs() }
        }
    }

    func serviceLogs(for vehicleId: UUID) -> [ServiceLog] {
        serviceLogs.filter { $0.vehicleId == vehicleId && !$0.isNeverDone }
            .sorted { $0.date > $1.date }
    }

    // Documents (receipts, insurance cards, registration…)
    var documents: [VehicleDocument] = [] {
        didSet {
            if !isDemo && activeUserId != nil { persistDocuments() }
        }
    }

    func documents(for vehicleId: UUID) -> [VehicleDocument] {
        documents.filter { $0.vehicleId == vehicleId }
            .sorted { $0.addedAt > $1.addedAt }
    }

    func fileURL(for document: VehicleDocument) -> URL {
        VehicleDocumentFiles.url(for: document, userId: activeUserId)
    }

    /// Saves the file to disk and adds the document. Returns nil if the write failed.
    @discardableResult
    func addDocument(
        vehicleId: UUID, title: String, category: DocumentCategory,
        kind: VehicleDocument.Kind, data: Data, serviceDate: Date? = nil
    ) -> VehicleDocument? {
        let id = UUID()
        let fileName: String
        do {
            fileName = try VehicleDocumentFiles.write(data, id: id, kind: kind, userId: activeUserId)
        } catch {
            ErrorReporter.report(error, "A document couldn't be saved", feature: .documents, details: [
                "category": category.rawValue, "kind": kind.rawValue, "size": "\(data.count / 1024) KB"
            ])
            return nil
        }
        let document = VehicleDocument(
            id: id, vehicleId: vehicleId, title: title, category: category,
            kind: kind, fileName: fileName, addedAt: .now, serviceDate: serviceDate
        )
        documents.append(document)
        AnalyticsService.shared.track(.documentAdded(category: category.rawValue, kind: kind.rawValue))
        return document
    }

    /// The service logged with this receipt, if there is one.
    func serviceLog(forReceipt document: VehicleDocument) -> ServiceLog? {
        serviceLogs.first { $0.receiptDocumentId == document.id }
    }

    /// When the service on a receipt was done. nil for other documents, and when it isn't known.
    func serviceDate(for document: VehicleDocument) -> Date? {
        guard document.category == .receipts else { return nil }
        return serviceLog(forReceipt: document)?.date ?? document.serviceDate
    }

    func updateDocument(_ document: VehicleDocument) {
        guard let index = documents.firstIndex(where: { $0.id == document.id }) else { return }
        documents[index] = document
    }

    func deleteDocument(_ document: VehicleDocument) {
        VehicleDocumentFiles.delete(document, userId: activeUserId)
        documents.removeAll { $0.id == document.id }
        AnalyticsService.shared.track(.documentDeleted(category: document.category.rawValue))
    }

    // Demo cars only. Real cars' items are worked out fresh each time: see `maintenanceItems(for:)`.
    private var demoMaintenanceItems: [MaintenanceItem] = []

    // Per-vehicle OEM maintenance schedule (flat list with recurrence metadata)
    // from the lookup service. Keyed by vehicle.id. Drives the Service Plan timeline.
    var oemSchedules: [UUID: [OEMScheduleItemInput]] = [:] {
        didSet {
            if !isDemo && activeUserId != nil { persistOEMSchedules() }
        }
    }

    func oemSchedule(for vehicleId: UUID) -> [OEMScheduleItemInput]? {
        oemSchedules[vehicleId]
    }

    // Per-vehicle OEM sources (manufacturer PDFs, dealer pages, etc.) —
    // rendered as clickable links in the Service Plan footer.
    var oemSources: [UUID: [OEMScheduleSource]] = [:] {
        didSet {
            if !isDemo && activeUserId != nil { persistOEMSources() }
        }
    }

    func oemSources(for vehicleId: UUID) -> [OEMScheduleSource] {
        oemSources[vehicleId] ?? []
    }

    /// How thoroughly each car's guide had been read when its schedule was saved (see `CarScheduleService.fullFormat`).
    private var scheduleFormats: [String: Int] {
        get { activeUserId.flatMap { UserDefaults.standard.dictionary(forKey: "scheduleFormats_\($0.uuidString)") as? [String: Int] } ?? [:] }
        set { if let id = activeUserId { UserDefaults.standard.set(newValue, forKey: "scheduleFormats_\(id.uuidString)") } }
    }

    // Cars whose schedule isn't here yet: being looked up, not found, or failed.
    private(set) var scheduleLookups: [UUID: ScheduleLookup] = [:] {
        didSet {
            if !isDemo && activeUserId != nil { persistScheduleLookups() }
        }
    }
    @ObservationIgnored private var lookupTasks: [UUID: Task<Void, Never>] = [:]

    func scheduleLookup(for vehicleId: UUID) -> ScheduleLookup? { scheduleLookups[vehicleId] }

    /// Gets the car's schedule in the background and keeps asking until there is an answer.
    /// A saved car answers at once; a new one takes a few minutes.
    func startScheduleLookup(for vehicleId: UUID) {
        guard !isDemo, let vehicle = vehicles.first(where: { $0.id == vehicleId }) else { return }
        var lookup = scheduleLookups[vehicleId] ?? ScheduleLookup()
        let isRetry = !lookup.isWaiting
        lookup.state = .looking
        // One that carries on after the app was closed isn't a new request.
        if isRetry || lookup.startedAt == nil {
            lookup.startedAt = .now
            AnalyticsService.shared.track(.scheduleRequested(vehicle, isRetry: isRetry))
        }
        scheduleLookups[vehicleId] = lookup
        lookupTasks[vehicleId]?.cancel()
        let user = activeUserId
        lookupTasks[vehicleId] = Task { @MainActor [weak self] in
            await self?.runScheduleLookup(vehicleId, lookup: lookup, retry: isRetry, user: user)
        }
    }

    @MainActor
    private func runScheduleLookup(_ id: UUID, lookup: ScheduleLookup, retry: Bool, user: UUID?) async {
        /// The car as it is now, or nil if it was removed or someone else signed in meanwhile.
        func car() -> Vehicle? {
            Task.isCancelled || activeUserId != user ? nil : vehicles.first { $0.id == id }
        }
        func finish(_ result: AIMaintenanceAnalyzer.AnalyzerResult, format: Int) {
            scheduleFormats[id.uuidString] = format
            oemSchedules[id] = result.schedule
            oemSources[id] = result.sources
            scheduleLookups[id] = nil
        }
        func trackReady(_ result: AIMaintenanceAnalyzer.AnalyzerResult, source: String, _ vehicle: Vehicle) {
            AnalyticsService.shared.track(.scheduleReady(
                vehicle, .init(source: source, items: result.schedule),
                seconds: lookup.startedAt.map { Int(Date.now.timeIntervalSince($0)) }
            ))
        }
        func show(_ state: ScheduleLookup.State) {
            if scheduleLookups[id]?.state != state { scheduleLookups[id]?.state = state }
        }

        /// Tells us that this person is left without a schedule. Once each time the lookup runs, however often it asks.
        var told: Set<ScheduleLookup.State> = [], toldOfError = false
        func tell(_ state: ScheduleLookup.State, _ vehicle: Vehicle) {
            guard told.insert(state).inserted else { return }
            if state != .looking { AnalyticsService.shared.track(.scheduleNotReady(vehicle, state: state.rawValue)) }
            let name = "\(String(vehicle.year)) \(vehicle.make) \(vehicle.model)", car = ["car": name, "engine": vehicle.engine ?? "not known"]
            switch state {
            case .looking: break
            case .waitingForTomorrow:
                ErrorReporter.problem("Someone was told to check back tomorrow for their schedule", feature: .schedule, details: car, daily: true)
            case .serviceOff:
                ErrorReporter.problem("Someone is waiting for a schedule and the lookup service isn't running", feature: .schedule, details: car, daily: true)
            case .ownerLimit:
                ErrorReporter.problem("Someone added as many cars as they can in a day", feature: .schedule, details: car, daily: true, isWarning: true)
            case .notFound:
                ErrorReporter.problem("No schedule was found for someone's car", feature: .schedule, details: car, per: name, isWarning: true)
            case .failed:
                ErrorReporter.problem("Someone's schedule couldn't be looked up", feature: .schedule, details: car, per: name)
            }
        }

        guard let vehicle = car() else { return }
        if let result = await AIMaintenanceAnalyzer.analyzeToyota(vehicle: vehicle) {
            if car() != nil {
                finish(result, format: CarScheduleService.fullFormat)
                trackReady(result, source: "toyota table", vehicle)
            }
            return
        }
        var retry = retry
        while let vehicle = car() {
            do {
                let answer = try await CarScheduleService.ask(for: vehicle, retry: retry)
                guard car() != nil else { return }
                if case .waiting(.ownerLimit) = answer {} else { retry = false }
                switch answer {
                case .ready(let found) where found.source == "none":
                    tell(.notFound, vehicle)
                    // Still show the oil change; the state remembers that there was no schedule.
                    if !vehicle.isElectric {
                        finish(AIMaintenanceAnalyzer.analyze(found: found, vehicle: vehicle), format: found.format ?? 1)
                        var lookup = lookup
                        lookup.state = .notFound
                        scheduleLookups[id] = lookup
                    }
                    return show(.notFound)
                case .ready(let found):
                    let result = AIMaintenanceAnalyzer.analyze(found: found, vehicle: vehicle)
                    finish(result, format: found.format ?? 1)
                    return trackReady(result, source: found.source, vehicle)
                case .waiting(let state):
                    tell(state, vehicle)
                    show(state)
                case .failed:
                    tell(.failed, vehicle)
                    return show(.failed)
                }
            } catch {
                print("🔧 [Lookup] Couldn't ask: \(error)") // no connection: keep trying
                if !toldOfError, !AlertText.isExpected(error) {
                    toldOfError = true
                    ErrorReporter.report(error, "The app couldn't ask for a schedule", feature: .schedule)
                }
            }
            try? await Task.sleep(for: .seconds(scheduleLookups[id]?.isForTomorrow == true ? 60 : 4))
        }
    }

    /// Lookups that were still running when the app was closed carry on.
    private func resumeScheduleLookups() {
        for (id, lookup) in scheduleLookups {
            // Cars saved as "not found" before the oil change was always shown get it now.
            let needsOil = lookup.state == .notFound && (oemSchedules[id] ?? []).isEmpty
                && vehicles.contains { $0.id == id && !$0.isElectric }
            if lookup.isWaiting || needsOil { startScheduleLookup(for: id) }
        }
    }

    /// What this car has due right now, from its schedule, its services and its mileage.
    func maintenanceItems(for vehicleId: UUID) -> [MaintenanceItem] {
        if isDemo { return demoMaintenanceItems.filter { $0.vehicleId == vehicleId } }
        guard let vehicle = vehicles.first(where: { $0.id == vehicleId }), let schedule = oemSchedules[vehicleId] else { return [] }
        // Say so when the mileages aren't from this exact car's own guide.
        let label = oemSources(for: vehicleId).first { $0.type != "none" && $0.label != nil }?.label
        return ServiceStatus.items(for: vehicle, schedule: schedule, logs: serviceLogs, sourceLabel: label)
    }

    func overdueItems(for vehicleId: UUID) -> [MaintenanceItem] {
        maintenanceItems(for: vehicleId).filter { $0.status == .overdue }
    }

    func dueSoonItems(for vehicleId: UUID) -> [MaintenanceItem] {
        maintenanceItems(for: vehicleId).filter { $0.status == .dueSoon }
    }

    /// The car's status in a few words, most urgent first. Home and Garage both use this.
    func statusSummary(for vehicleId: UUID) -> String {
        let items = maintenanceItems(for: vehicleId)
        func count(_ status: MaintenanceStatus) -> Int { items.filter { $0.status == status }.count }
        if count(.overdue) > 0 { return "\(count(.overdue)) overdue" }
        if count(.dueSoon) > 0 { return "\(count(.dueSoon)) due soon" }
        if count(.noRecord) > 0 { return "\(count(.noRecord)) to check" }
        return statusWhenNothingIsDue(for: vehicleId)
    }

    /// It's only "All good" when there's something to judge the car against.
    func statusWhenNothingIsDue(for vehicleId: UUID) -> String {
        if !isDemo, (oemSchedule(for: vehicleId) ?? []).isEmpty {
            let lookup = scheduleLookup(for: vehicleId)
            return lookup?.isForTomorrow == true ? "Waiting" : lookup?.isWaiting == true ? "Loading…" : "No schedule"
        }
        // Only the car's own dashboard knows what's due.
        return canTellWhatsDue(for: vehicleId) ? "All good" : "See logbook"
    }

    /// False when the car has no schedule, or one without a single mileage: we can't say what's due.
    func canTellWhatsDue(for vehicleId: UUID) -> Bool {
        isDemo || (oemSchedule(for: vehicleId) ?? []).contains { $0.firstDueMiles != nil || $0.intervalMiles != nil }
    }

    var alertCount: Int {
        guard let id = selectedVehicleId else { return 0 }
        return overdueItems(for: id).count + dueSoonItems(for: id).count
    }

    // MARK: - Reference / Knowledge Data (always available, NOT user-specific)

    var diagnosticLights: [DiagnosticLight] { ReferenceData.diagnosticLights }
    var noiseDiagnoses: [NoiseDiagnosis] { ReferenceData.noiseDiagnoses }
    var carSystems: [CarSystem] { ReferenceData.carSystems }
    var articles: [LearningArticle] { ReferenceData.articles }

    // Sheet presentation state
    var showQuickLog = false
    var showSettings = false
    var showAddVehicle = false
    var showPaywall = false
    var showMileageUpdater = false
    var showEditVehicle = false
    var showServiceAlerts = false
    var showDemoWriteAlert = false

    // Tab selection
    var selectedTab: AppTab = .home
    /// Which half of the Learn screen is showing (Learn or Diagnose).
    var learnTab: LearnTab = .learn

    // MARK: - Init

    init() {
        // Start empty — data loads when configure(for:) is called after auth
    }

    // MARK: - User Scoping

    /// Called after login/signup to load data for the authenticated user.
    /// All persistence files are scoped to this userId.
    func configure(for userId: UUID) {
        activeUserId = userId
        sendsReceiptsToOpenAI = UserDefaults.standard.object(forKey: "sendsReceiptsToOpenAI_\(userId.uuidString)") as? Bool
        receiptScansUsed = UserDefaults.standard.integer(forKey: "receiptScansUsed_\(userId.uuidString)")

        // Load this user's persisted data (empty arrays if new user)
        vehicles = loadVehicles() ?? []
        serviceLogs = loadServiceLogs() ?? []
        documents = loadDocuments() ?? []
        oemSchedules = loadOEMSchedules() ?? [:]
        oemSources = loadOEMSources() ?? [:]
        scheduleLookups = loadScheduleLookups() ?? [:]

        // Restore this user's selected vehicle
        if let savedId = UserDefaults.standard.string(forKey: "selectedVehicleId_\(userId.uuidString)"),
           let uuid = UUID(uuidString: savedId),
           vehicles.contains(where: { $0.id == uuid }) {
            selectedVehicleId = uuid
        } else {
            selectedVehicleId = vehicles.first?.id
        }

        addMissingOilChanges()
        backfillBodyStyles()
        resumeScheduleLookups()
        refreshEstimatedSchedules()
    }

    /// For an account that hasn't finished setup on this phone: brings back its cars, from this phone
    /// or else the server (a new phone, or the app was reinstalled). Returns false if it has none.
    /// Service history and documents are only on the phone they were added on.
    @MainActor
    func restoreCars(for userId: UUID) async throws -> Bool {
        if vehicles.isEmpty {
            let saved = try await SupabaseManager.fetchVehicles(userId: userId)
            guard activeUserId == userId else { throw CancellationError() } // signed out meanwhile
            guard !saved.isEmpty else { return false }
            vehicles = saved
            selectedVehicleId = saved.first?.id
            backfillBodyStyles()
        }
        for vehicle in vehicles where oemSchedules[vehicle.id] == nil {
            scheduleLookups[vehicle.id] = ScheduleLookup() // carries on if the app closes before it starts
            Task { await settleEngine(for: vehicle) }
        }
        hasCompletedOnboarding = true
        return true
    }

    /// Schedules are saved per engine, which the server doesn't store with the car: work it out from
    /// the VIN and the engines this car was sold with, as setup does, then get the schedule.
    /// Left unknown if that doesn't settle it, the same as answering "I'm not sure" in setup.
    @MainActor
    private func settleEngine(for vehicle: Vehicle) async {
        let user = activeUserId
        var engine = vehicle.engine
        if engine == nil, let vin = vehicle.vin { engine = try? await NHTSAVINService.decodeVIN(vin).engine }
        for _ in 0..<15 {
            if let options = try? await CarScheduleService.engines(for: vehicle) {
                engine = CarScheduleService.knownEngine(from: options, vin: engine)
                break
            }
            try? await Task.sleep(for: .seconds(1))
        }
        guard activeUserId == user, let index = vehicles.firstIndex(where: { $0.id == vehicle.id }) else { return }
        vehicles[index].engine = engine
        startScheduleLookup(for: vehicle.id)
    }

    /// Saved cars get the newer shared schedule when theirs could be better: ones saved before we kept every
    /// item in the guide, Hondas and Acuras saved while nearly every service was left to the dashboard, and cars
    /// that only had dealers' mileages because we hadn't found the carmaker's guide. Only the schedule changes;
    /// logged services stay.
    private func refreshEstimatedSchedules() {
        guard !isDemo else { return }
        let usual: Set = ["Tire rotation", "Engine air filter", "Spark plugs", "Engine coolant"] // these now have a mileage
        let user = activeUserId
        for vehicle in vehicles where scheduleLookups[vehicle.id] == nil && oemSchedules[vehicle.id]?.isEmpty == false {
            let isPartial = scheduleFormats[vehicle.id.uuidString, default: 1] < CarScheduleService.fullFormat
            let fromDealers = oemSources(for: vehicle.id).contains { $0.type == "dealer" }
            let leftToDashboard = ["honda", "acura"].contains(vehicle.make.lowercased())
                && (oemSchedules[vehicle.id] ?? []).contains { $0.timing == .dashboard && usual.contains($0.name) }
            // Toyotas have their own table, which already lists everything.
            let isToyotaTable = ToyotaScheduleService.handles(vehicle) && !fromDealers
                && !oemSources(for: vehicle.id).contains { $0.name.hasSuffix(" maintenance guide") }
            guard (isPartial && !isToyotaTable) || fromDealers || leftToDashboard else { continue }
            Task { @MainActor [weak self] in
                guard case .ready(let found)? = try? await CarScheduleService.ask(for: vehicle), found.source != "none",
                      let self, self.activeUserId == user, self.vehicles.contains(where: { $0.id == vehicle.id }) else { return }
                let isFuller = isPartial && (found.format ?? 1) >= CarScheduleService.fullFormat
                guard isFuller || leftToDashboard || (fromDealers && found.source != "dealers") else { return } // nothing better yet
                let result = AIMaintenanceAnalyzer.analyze(found: found, vehicle: vehicle)
                guard !result.schedule.isEmpty else { return }
                self.oemSchedules[vehicle.id] = OEMScheduleItemInput.marking(
                    result.schedule, addedSince: self.oemSchedules[vehicle.id] ?? [], on: .now
                )
                self.oemSources[vehicle.id] = result.sources
                self.scheduleFormats[vehicle.id.uuidString] = found.format ?? 1
                AnalyticsService.shared.track(.scheduleImproved(vehicle, .init(source: found.source, items: result.schedule)))
            }
        }
    }

    /// Cars saved before body style was stored get it from their VIN, so the
    /// car picture shows the right body (a C-Class sedan, not the convertible). Pickups get their cab the same way.
    private func backfillBodyStyles() {
        // Normalize raw NHTSA classes ("Sedan/Saloon") saved by an earlier build.
        for index in vehicles.indices {
            if let style = vehicles[index].bodyStyle, !Vehicle.bodyStyleOptions.contains(style) {
                vehicles[index].bodyStyle = Vehicle.bodyStyle(fromNHTSA: style)
            }
        }
        let missing = vehicles.filter {
            ($0.bodyStyle == nil || ($0.bodyStyle == "Truck" && $0.cab == nil)) && ($0.vin?.count ?? 0) == 17
        }
        guard !missing.isEmpty else { return }
        Task {
            for vehicle in missing {
                guard let vin = vehicle.vin,
                      let decoded = try? await NHTSAVINService.decodeVIN(vin),
                      let index = vehicles.firstIndex(where: { $0.id == vehicle.id })
                else { continue }
                if vehicles[index].bodyStyle == nil { vehicles[index].bodyStyle = Vehicle.bodyStyle(fromNHTSA: decoded.bodyClass) }
                vehicles[index].cab = decoded.cab ?? ""
            }
        }
    }

    /// Schedules saved before every car with an engine was given an oil change mileage.
    private func addMissingOilChanges() {
        for vehicle in vehicles where !vehicle.isElectric {
            guard var schedule = oemSchedules[vehicle.id], !schedule.isEmpty,
                  !schedule.contains(where: { $0.category == "oil" && ($0.resolvedIntervalMiles ?? 0) > 0 }),
                  // Something must show that there is an engine.
                  vehicle.engine?.isEmpty == false || schedule.contains(where: { ["oil", "ignition"].contains($0.category) })
            else { continue }
            let dashboardDecides = schedule.contains { $0.category == "oil" && $0.timing == .dashboard }
            let oil = CarScheduleService.typicalOilChange(for: vehicle, dashboardDecides: dashboardDecides)
            schedule.removeAll { $0.name == oil.name }
            schedule.insert(.make(
                name: oil.name, action: oil.action, category: oil.category, type: oil.type,
                intervalMiles: oil.everyMiles, firstDueMiles: oil.firstMiles, subsequentIntervalMiles: nil, note: oil.note
            ), at: 0)
            oemSchedules[vehicle.id] = schedule
        }
    }

    /// Called on logout — wipes all in-memory user data, no files touched.
    func clear() {
        MileageReminderScheduler.cancelAll()
        activeUserId = nil
        sendsReceiptsToOpenAI = nil
        receiptScansUsed = 0
        vehicles = []
        serviceLogs = []
        documents = []
        demoMaintenanceItems = []
        oemSchedules = [:]
        oemSources = [:]
        lookupTasks.values.forEach { $0.cancel() }
        lookupTasks = [:]
        scheduleLookups = [:]
        selectedVehicleId = nil
        isDemo = false
        selectedTab = .home
        showQuickLog = false
        showSettings = false
        showAddVehicle = false
        showPaywall = false
        showMileageUpdater = false
        showEditVehicle = false
        showServiceAlerts = false
    }

    // MARK: - Demo Write Guard

    /// Returns true if in demo mode (write should be blocked).
    /// Sets showDemoWriteAlert to present the prompt to the user.
    func guardWrite() -> Bool {
        if isDemo {
            showDemoWriteAlert = true
            return true
        }
        return false
    }

    // MARK: - Actions

    /// Every "Add vehicle" button goes through here: the first car is free, another one shows Reevvv Plus first.
    func startAddingVehicle() {
        if vehicles.isEmpty { showAddVehicle = true } else { showPaywall = true }
    }

    /// The person picked another car. Setting `selectedVehicleId` itself also happens when a car is added or opened.
    func switchVehicle(to id: UUID?) {
        guard id != selectedVehicleId else { return }
        selectedVehicleId = id
        AnalyticsService.shared.track(.vehicleSwitched(count: vehicles.count))
    }

    func addVehicle(_ vehicle: Vehicle) {
        var vehicle = vehicle
        // The odometer reading entered when adding the car is the first update.
        if vehicle.mileageUpdatedAt == nil { vehicle.mileageUpdatedAt = .now }
        vehicle.serviceTrackingStart = vehicle.serviceTrackingStart ?? vehicle.mileage
        vehicles.append(vehicle)
        selectedVehicleId = vehicle.id
        // Making new pictures takes up to a minute or two: start now, while the person answers the setup questions.
        if !isDemo { CarAngle.allCases.forEach { CarImageStore.shared.load(vehicle, $0) } }
        askForReminderPermission()
    }

    /// First natural moment to ask for notification permission: the user just entered mileage.
    private func askForReminderPermission() {
        guard shouldScheduleMileageReminders else { return }
        MileageReminderScheduler.requestPermissionIfNeeded(thenSchedule: vehicles)
    }

    /// Replaces a vehicle's details (edit sheet). Stamps the mileage date when
    /// the odometer value changed.
    func updateVehicle(_ updated: Vehicle) {
        guard let index = vehicles.firstIndex(where: { $0.id == updated.id }) else { return }
        var updated = updated
        let saved = vehicles[index]
        updated.serviceTrackingStart = saved.serviceTrackingStart ?? saved.mileage
        updated.mileageUpdatedAt = updated.mileage == saved.mileage ? saved.mileageUpdatedAt : .now
        vehicles[index] = updated
    }

    /// Puts a car in another car's place; the ones between shift along. Every list of cars uses this order.
    func moveVehicle(_ id: UUID, to otherId: UUID) {
        guard let from = vehicles.firstIndex(where: { $0.id == id }),
              let to = vehicles.firstIndex(where: { $0.id == otherId }), from != to else { return }
        var reordered = vehicles
        reordered.insert(reordered.remove(at: from), at: to)
        vehicles = reordered // one change, so it's saved once
    }

    func removeVehicle(_ vehicle: Vehicle) {
        AnalyticsService.shared.track(.vehicleRemoved(vehicle))
        vehicles.removeAll { $0.id == vehicle.id }
        serviceLogs.removeAll { $0.vehicleId == vehicle.id }
        for document in documents where document.vehicleId == vehicle.id {
            VehicleDocumentFiles.delete(document, userId: activeUserId)
        }
        documents.removeAll { $0.vehicleId == vehicle.id }
        oemSchedules.removeValue(forKey: vehicle.id)
        oemSources.removeValue(forKey: vehicle.id)
        scheduleFormats[vehicle.id.uuidString] = nil
        lookupTasks.removeValue(forKey: vehicle.id)?.cancel()
        scheduleLookups.removeValue(forKey: vehicle.id)
        if selectedVehicleId == vehicle.id {
            selectedVehicleId = vehicles.first?.id
        }
    }

    /// Saves the services logged together: one log each, with the same date, shop and mileage.
    func addVisit(_ logs: [ServiceLog], how: AnalyticsEvent.LogMethod) {
        guard !logs.isEmpty else { return }
        logs.forEach(addServiceLog)
        AnalyticsService.shared.track(.serviceLogged(
            how: how, categories: logs.map(\.category.rawValue),
            hasReceipt: logs.contains { $0.receiptDocumentId != nil }, hasCost: logs.contains { $0.cost > 0 }
        ))
    }

    private func addServiceLog(_ log: ServiceLog) {
        serviceLogs.insert(log, at: 0)
        if let index = vehicles.firstIndex(where: { $0.id == log.vehicleId }) {
            // An older service can be logged later, so keep the latest date.
            vehicles[index].lastService = max(vehicles[index].lastService ?? log.date, log.date)
            // The car had at least this many miles on the day of the service.
            if log.mileage > vehicles[index].mileage {
                updateMileage(log.mileage, for: log.vehicleId, readOn: min(log.date, .now))
            }
        }
    }

    /// Saves an edited visit in one change: `updated` replaces the logs with the
    /// same ids, and `removedIds` are deleted.
    func updateServiceLogs(_ updated: [ServiceLog], removing removedIds: Set<UUID>) {
        var logs = serviceLogs
        logs.removeAll { removedIds.contains($0.id) }
        for log in updated {
            if let index = logs.firstIndex(where: { $0.id == log.id }) { logs[index] = log }
        }
        serviceLogs = logs
        refreshLastService(for: Set(updated.map(\.vehicleId)))
        AnalyticsService.shared.track(.visitEdited)
    }

    /// Deletes service logs, e.g. every service in a visit.
    func deleteServiceLogs(ids: Set<UUID>) {
        let vehicleIds = Set(serviceLogs.filter { ids.contains($0.id) }.map(\.vehicleId))
        serviceLogs.removeAll { ids.contains($0.id) }
        refreshLastService(for: vehicleIds)
        AnalyticsService.shared.track(.visitDeleted(services: ids.count))
    }

    /// Keeps each vehicle's last-service date in step with its remaining logs.
    private func refreshLastService(for vehicleIds: Set<UUID>) {
        for id in vehicleIds {
            guard let index = vehicles.firstIndex(where: { $0.id == id }) else { continue }
            vehicles[index].lastService = serviceLogs(for: id).first?.date
        }
    }

    /// Saves the owner's answers to the setup questions, replacing any earlier ones for this car.
    func storeSetupAnswers(_ answers: [ServiceLog], for vehicleId: UUID) {
        serviceLogs = answers + serviceLogs.filter { !($0.vehicleId == vehicleId && $0.isBaselineEstimate) }
    }

    /// Saves when the owner says a service was last done, replacing their earlier answer about it.
    func storeAnswer(_ answer: ServiceLog) {
        serviceLogs = [answer] + serviceLogs.filter {
            !($0.vehicleId == answer.vehicleId && $0.isBaselineEstimate && $0.name == answer.name)
        }
    }

    #if DEBUG
    /// `-refreshSchedule` launch flag: re-runs the schedule lookup for a car
    /// and replaces its schedule, sources and AI items. Service history is kept.
    func debugRefreshSchedule(for vehicleId: UUID) async {
        guard let vehicle = vehicles.first(where: { $0.id == vehicleId }) else { return }
        startScheduleLookup(for: vehicle.id)
    }
    #endif

    func updateMileage(_ mileage: Int) {
        guard let id = selectedVehicleId ?? vehicles.first?.id else { return }
        updateMileage(mileage, for: id)
    }

    func updateMileage(_ mileage: Int, for vehicleId: UUID, readOn date: Date = .now) {
        guard let index = vehicles.firstIndex(where: { $0.id == vehicleId }) else { return }
        if vehicles[index].serviceTrackingStart == nil {
            vehicles[index].serviceTrackingStart = vehicles[index].mileage
        }
        vehicles[index].mileage = mileage
        vehicles[index].mileageUpdatedAt = date
        askForReminderPermission()
    }

    /// The user confirmed the saved odometer is still right — just record today's date.
    func confirmMileage(for vehicleId: UUID) {
        guard let index = vehicles.firstIndex(where: { $0.id == vehicleId }) else { return }
        vehicles[index].mileageUpdatedAt = .now
        askForReminderPermission()
    }

    // MARK: - Demo Mode

    private func loadDemoData() {
        var demoVehicles = DemoData.vehicles
        #if DEBUG
        if let days = MileageReminder.debugAgeDays {
            let date = Calendar.current.date(byAdding: .day, value: -days, to: .now)
            for index in demoVehicles.indices { demoVehicles[index].mileageUpdatedAt = date }
        }
        #endif
        vehicles = demoVehicles
        serviceLogs = DemoData.serviceLogs
        documents = []
        demoMaintenanceItems = DemoData.maintenanceItems
        oemSchedules = DemoData.oemSchedules
        selectedVehicleId = DemoData.vehicleHondaId
    }

    private func clearDemoData() {
        vehicles = loadVehicles() ?? []
        serviceLogs = loadServiceLogs() ?? []
        documents = loadDocuments() ?? []
        demoMaintenanceItems = []
        oemSchedules = loadOEMSchedules() ?? [:]
        oemSources = loadOEMSources() ?? [:]
        selectedVehicleId = vehicles.first?.id
        resumeScheduleLookups()
    }

    // MARK: - Account Deletion

    /// Removes everything this phone saved for `userId`: data files, document scans and settings.
    /// Goes by the user id in the name, so data added later is covered as long as its name has it.
    static func deleteLocalData(for userId: UUID, in folder: URL = docsDir, defaults: UserDefaults = .standard) {
        let fm = FileManager.default
        let id = userId.uuidString
        for parent in [folder, folder.appendingPathComponent("vehicle_documents", isDirectory: true)] {
            for name in (try? fm.contentsOfDirectory(atPath: parent.path)) ?? [] where name.contains(id) {
                do { try fm.removeItem(at: parent.appendingPathComponent(name)) }
                catch {
                    print("🗑️ [DeleteAccount] Couldn't remove \(name): \(error)")
                    ErrorReporter.report(error, "A deleted account's file is still on the phone", feature: .account)
                }
            }
        }
        for key in defaults.dictionaryRepresentation().keys where key.hasSuffix("_\(id)") {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: - Persistence (scoped to activeUserId)

    static let docsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    private func fileURL(for filename: String) -> URL {
        guard let uid = activeUserId else {
            // Fallback — should never persist without a user, but prevent crashes
            return Self.docsDir.appendingPathComponent("\(filename).json")
        }
        return Self.docsDir.appendingPathComponent("\(filename)_\(uid.uuidString).json")
    }

    private func persistVehicles() {
        SavedFile.write(vehicles, to: fileURL(for: "autoguard_vehicles"), what: "cars")
    }

    private func persistServiceLogs() {
        SavedFile.write(serviceLogs, to: fileURL(for: "autoguard_service_logs"), what: "services")
    }

    private func persistDocuments() {
        SavedFile.write(documents, to: fileURL(for: "autoguard_documents"), what: "documents")
    }

    private func loadDocuments() -> [VehicleDocument]? {
        guard activeUserId != nil else { return nil }
        return SavedFile.read([VehicleDocument].self, from: fileURL(for: "autoguard_documents"), what: "documents")?.map { $0.separatingServiceDate() }
    }

    private func loadVehicles() -> [Vehicle]? {
        guard activeUserId != nil else { return nil }
        return SavedFile.read([Vehicle].self, from: fileURL(for: "autoguard_vehicles"), what: "cars")
    }

    private func loadServiceLogs() -> [ServiceLog]? {
        guard activeUserId != nil else { return nil }
        // Older versions saved a past service even for questions the owner skipped.
        return SavedFile.read([ServiceLog].self, from: fileURL(for: "autoguard_service_logs"), what: "services")?
            .filter { !($0.isBaselineEstimate && $0.notes == "Status: unknown") }
    }

    private func persistOEMSchedules() {
        SavedFile.write(oemSchedules, to: fileURL(for: "autoguard_oem_schedules"), what: "schedules")
    }

    private func loadOEMSchedules() -> [UUID: [OEMScheduleItemInput]]? {
        guard activeUserId != nil else { return nil }
        return SavedFile.read([UUID: [OEMScheduleItemInput]].self, from: fileURL(for: "autoguard_oem_schedules"), what: "schedules")
    }

    private func persistOEMSources() {
        SavedFile.write(oemSources, to: fileURL(for: "autoguard_oem_sources"), what: "schedule sources")
    }

    private func persistScheduleLookups() {
        SavedFile.write(scheduleLookups, to: fileURL(for: "autoguard_schedule_lookups"), what: "schedule lookups")
    }

    private func loadScheduleLookups() -> [UUID: ScheduleLookup]? {
        guard activeUserId != nil else { return nil }
        return SavedFile.read([UUID: ScheduleLookup].self, from: fileURL(for: "autoguard_schedule_lookups"), what: "schedule lookups")
    }

    private func loadOEMSources() -> [UUID: [OEMScheduleSource]]? {
        guard activeUserId != nil else { return nil }
        return SavedFile.read([UUID: [OEMScheduleSource]].self, from: fileURL(for: "autoguard_oem_sources"), what: "schedule sources")
    }
}

enum AppTab: String, CaseIterable, Identifiable {
    case home = "Home"
    case garage = "Garage"
    case learn = "Learn"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .home: return "house.fill"
        case .learn: return "book.fill"
        case .garage: return "car.fill"
        }
    }
}
