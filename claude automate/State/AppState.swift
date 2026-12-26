import SwiftUI

@Observable
class AppState {
    // MARK: - Data Mode

    /// When true, the app shows demo sample data. When false (default), all user
    /// data arrays start empty — only data the user has personally added is shown.
    /// Demo mode is explicitly opt-in (e.g. from an empty garage "Explore demo" button).
    var isDemo: Bool = false {
        didSet {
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

    /// Mirrors changes to Supabase while a user is signed in. nil while
    /// loading, logged out, or for local-only debug sessions, so loading saved
    /// data doesn't send it all back up.
    @ObservationIgnored private var cloud: CloudSync? = nil

    // Onboarding — scoped to user
    var hasCompletedOnboarding: Bool {
        get {
            guard let uid = activeUserId else { return false }
            return UserDefaults.standard.bool(forKey: "hasCompletedOnboarding_\(uid.uuidString)")
        }
        set {
            guard let uid = activeUserId else { return }
            UserDefaults.standard.set(newValue, forKey: "hasCompletedOnboarding_\(uid.uuidString)")
        }
    }
    var showOnboarding = false

    // MARK: - User Data (starts EMPTY for new users)

    // Vehicles
    var vehicles: [Vehicle] = [] {
        didSet {
            if !isDemo && activeUserId != nil {
                persistVehicles()
                cloud?.vehiclesChanged(from: oldValue, to: vehicles)
            }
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
            if !isDemo && activeUserId != nil {
                persistServiceLogs()
                cloud?.serviceLogsChanged(from: oldValue, to: serviceLogs)
            }
        }
    }

    func serviceLogs(for vehicleId: UUID) -> [ServiceLog] {
        serviceLogs.filter { $0.vehicleId == vehicleId }
            .sorted { $0.date > $1.date }
    }

    // Documents (receipts, insurance cards, registration…)
    var documents: [VehicleDocument] = [] {
        didSet {
            if !isDemo && activeUserId != nil {
                persistDocuments()
                cloud?.documentsChanged(from: oldValue, to: documents, localFolder: VehicleDocumentFiles.folder(for: activeUserId))
            }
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
        kind: VehicleDocument.Kind, data: Data
    ) -> VehicleDocument? {
        let id = UUID()
        guard let fileName = try? VehicleDocumentFiles.write(data, id: id, kind: kind, userId: activeUserId) else {
            return nil
        }
        let document = VehicleDocument(
            id: id, vehicleId: vehicleId, title: title, category: category,
            kind: kind, fileName: fileName, addedAt: .now
        )
        documents.append(document)
        return document
    }

    func updateDocument(_ document: VehicleDocument) {
        guard let index = documents.firstIndex(where: { $0.id == document.id }) else { return }
        documents[index] = document
    }

    func deleteDocument(_ document: VehicleDocument) {
        VehicleDocumentFiles.delete(document, userId: activeUserId)
        documents.removeAll { $0.id == document.id }
    }

    // Maintenance Items
    var maintenanceItems: [MaintenanceItem] = [] {
        didSet {
            if !isDemo && activeUserId != nil {
                persistMaintenanceItems()
                cloud?.maintenanceItemsChanged(from: oldValue, to: maintenanceItems)
            }
        }
    }

    // Per-vehicle OEM maintenance schedule (flat list with recurrence metadata)
    // from the lookup service. Keyed by vehicle.id. Drives the Service Plan timeline.
    var oemSchedules: [UUID: [OEMScheduleItemInput]] = [:] {
        didSet {
            if !isDemo && activeUserId != nil {
                persistOEMSchedules()
                cloud?.oemChanged(oldSchedules: oldValue, newSchedules: oemSchedules, oldSources: oemSources, newSources: oemSources)
            }
        }
    }

    func oemSchedule(for vehicleId: UUID) -> [OEMScheduleItemInput]? {
        oemSchedules[vehicleId]
    }

    // Per-vehicle OEM sources (manufacturer PDFs, dealer pages, etc.) —
    // rendered as clickable links in the Service Plan footer.
    var oemSources: [UUID: [OEMScheduleSource]] = [:] {
        didSet {
            if !isDemo && activeUserId != nil {
                persistOEMSources()
                cloud?.oemChanged(oldSchedules: oemSchedules, newSchedules: oemSchedules, oldSources: oldValue, newSources: oemSources)
            }
        }
    }

    func oemSources(for vehicleId: UUID) -> [OEMScheduleSource] {
        oemSources[vehicleId] ?? []
    }

    // Cars whose schedule isn't here yet: being looked up, not found, or failed.
    private(set) var scheduleLookups: [UUID: ScheduleLookup] = [:] {
        didSet {
            if !isDemo && activeUserId != nil { persistScheduleLookups() }
        }
    }
    @ObservationIgnored private var lookupTasks: [UUID: Task<Void, Never>] = [:]

    func scheduleLookup(for vehicleId: UUID) -> ScheduleLookup? { scheduleLookups[vehicleId] }

    /// What to say about a car with nothing overdue or due soon. It's only "All good" when
    /// there's something to judge the car against. Home and Garage both use this.
    func statusWhenNothingIsDue(for vehicleId: UUID) -> String {
        if !isDemo, (oemSchedule(for: vehicleId) ?? []).isEmpty {
            let lookup = scheduleLookup(for: vehicleId)
            return lookup?.isForTomorrow == true ? "Waiting" : lookup?.isWaiting == true ? "Loading…" : "No schedule"
        }
        // Only the car's own dashboard knows what's due.
        return canTellWhatsDue(for: vehicleId) ? "All good" : "See logbook"
    }

    /// Gets the car's schedule in the background and keeps asking until there is an answer.
    /// A saved car answers at once; a new one takes a few minutes.
    func startScheduleLookup(for vehicleId: UUID, answers: [String: String]? = nil, oilMileage: String? = nil) {
        guard !isDemo, vehicles.contains(where: { $0.id == vehicleId }) else { return }
        var lookup = scheduleLookups[vehicleId] ?? ScheduleLookup()
        let isRetry = !lookup.isWaiting
        lookup.state = .looking
        if let answers { lookup.answers = answers }
        if let oilMileage { lookup.oilMileage = oilMileage }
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
        func finish(_ result: AIMaintenanceAnalyzer.AnalyzerResult) {
            maintenanceItems.removeAll { $0.vehicleId == id && ($0.category.hasPrefix("baseline-") || $0.category.hasPrefix("ai-")) }
            maintenanceItems.append(contentsOf: result.items)
            oemSchedules[id] = result.schedule
            oemSources[id] = result.sources
            scheduleLookups[id] = nil
        }
        func show(_ state: ScheduleLookup.State) {
            if scheduleLookups[id]?.state != state { scheduleLookups[id]?.state = state }
        }

        guard let vehicle = car() else { return }
        if let result = await AIMaintenanceAnalyzer.analyzeToyota(
            vehicle: vehicle, answers: lookup.answers, oilMileage: lookup.oilMileage) {
            if car() != nil { finish(result) }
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
                    // Still show the oil change; the state remembers that there was no schedule.
                    if !vehicle.isElectric {
                        finish(AIMaintenanceAnalyzer.analyze(
                            found: found, vehicle: vehicle, answers: lookup.answers, oilMileage: lookup.oilMileage))
                        var lookup = lookup
                        lookup.state = .notFound
                        scheduleLookups[id] = lookup
                    }
                    return show(.notFound)
                case .ready(let found):
                    return finish(AIMaintenanceAnalyzer.analyze(
                        found: found, vehicle: vehicle, answers: lookup.answers, oilMileage: lookup.oilMileage))
                case .waiting(let state): show(state)
                case .failed: return show(.failed)
                }
            } catch {
                print("🔧 [Lookup] Couldn't ask: \(error)") // no connection: keep trying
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

    func maintenanceItems(for vehicleId: UUID) -> [MaintenanceItem] {
        maintenanceItems.filter { $0.vehicleId == vehicleId }
    }

    func overdueItems(for vehicleId: UUID) -> [MaintenanceItem] {
        maintenanceItems(for: vehicleId).filter { $0.status == .overdue }
    }

    func dueSoonItems(for vehicleId: UUID) -> [MaintenanceItem] {
        maintenanceItems(for: vehicleId).filter { $0.status == .dueSoon }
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
    /// All persistence files are scoped to this userId. `syncToCloud: false`
    /// keeps a debug session from touching the server.
    func configure(for userId: UUID, syncToCloud: Bool = true) {
        let current = cloud?.userId == userId ? cloud : nil
        cloud = nil // Loading saved data isn't a change to send.
        activeUserId = userId

        // Load this user's persisted data (empty arrays if new user)
        vehicles = loadVehicles() ?? []
        serviceLogs = loadServiceLogs() ?? []
        documents = loadDocuments() ?? []
        maintenanceItems = loadMaintenanceItems() ?? []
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

        if syncToCloud {
            let sync = current ?? CloudSync(userId: userId)
            cloud = sync
            sync.decideRestore(phoneIsEmpty: vehicles.isEmpty)
            // Queued before the repairs below so the cars reach the server first.
            syncNow()
        }
        addMissingOilChanges()
        repairScheduleDerivedItems()
        backfillBodyStyles()
        resumeScheduleLookups()
    }

    private var localSnapshot: CloudSync.Snapshot {
        CloudSync.Snapshot(
            vehicles: vehicles, serviceLogs: serviceLogs, maintenanceItems: maintenanceItems,
            documents: documents, oemSchedules: oemSchedules, oemSources: oemSources
        )
    }

    /// Sends anything the server may be missing, and finishes bringing down the
    /// user's saved data if that hasn't worked yet. Called at sign-in and each
    /// time the app comes to the front.
    func syncNow() {
        guard let sync = cloud, !isDemo else { return }
        sync.pushAllIfNeeded(localSnapshot, localFolder: VehicleDocumentFiles.folder(for: sync.userId))
        guard sync.needsRestore, !sync.isRestoring else { return }
        sync.isRestoring = true
        isLookingForSavedData = true
        Task {
            await restore(from: sync)
            sync.isRestoring = false
        }
        Task {
            // Don't hold anyone up on a bad connection; the restore carries on behind the screens.
            try? await Task.sleep(for: .seconds(10))
            if cloud === sync { isLookingForSavedData = false }
        }
    }

    private func restore(from sync: CloudSync) async {
        /// False once the user logged out, switched accounts or opened the demo; then leave things as they are.
        func stillCurrent() -> Bool { cloud === sync && activeUserId == sync.userId && !isDemo }
        defer { if cloud === sync { isLookingForSavedData = false } }

        let saved: (snapshot: CloudSync.Snapshot, documents: [DocumentRecord])
        do {
            saved = try await sync.fetchSaved()
        } catch {
            print("CloudSync: restore failed, will try again: \(error)")
            return
        }
        guard stillCurrent() else { return }

        let known = Set(vehicles.map(\.id))
        let merged = CloudSync.merge(phone: localSnapshot, saved: saved.snapshot)
        cloud = nil // Don't send what just came down straight back up.
        vehicles = merged.vehicles
        serviceLogs = merged.serviceLogs
        maintenanceItems = merged.maintenanceItems
        oemSchedules = merged.oemSchedules
        oemSources = merged.oemSources
        cloud = sync

        let restored = vehicles.filter { !known.contains($0.id) }
        if !restored.isEmpty {
            if selectedVehicleId == nil { selectedVehicleId = vehicles.first?.id }
            addMissingOilChanges()
            repairScheduleDerivedItems()
            backfillBodyStyles()
            for vehicle in restored where oemSchedules[vehicle.id] == nil { startScheduleLookup(for: vehicle.id) }
            // Someone with cars on the server has been through onboarding.
            if !hasCompletedOnboarding { hasCompletedOnboarding = true }
            cloudRestoreCount += 1
        }
        isLookingForSavedData = false

        var complete = true
        let folder = VehicleDocumentFiles.folder(for: sync.userId)
        for row in saved.documents where !documents.contains(where: { $0.id == row.id }) {
            let result = await sync.download(row, to: folder)
            guard stillCurrent() else { return }
            switch result {
            case .ready(let document):
                // The car may have been deleted while this was on its way.
                guard vehicles.contains(where: { $0.id == document.vehicleId }) else {
                    VehicleDocumentFiles.delete(document, userId: sync.userId)
                    continue
                }
                cloud = nil
                documents.append(document)
                cloud = sync
            case .gone: break
            case .failed: complete = false
            }
        }
        if complete { sync.markRestored() }
    }

    /// True for a moment after sign-in on a phone with no cars, while we ask the server for them.
    private(set) var isLookingForSavedData = false

    /// Goes up each time the user's data is restored from Supabase, so the
    /// root view can leave onboarding.
    private(set) var cloudRestoreCount = 0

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
            maintenanceItems.removeAll { $0.vehicleId == vehicle.id && $0.category == "ai-oil" }
            // repairScheduleDerivedItems, which runs next, works out when it's due.
            maintenanceItems.append(MaintenanceItem(
                id: UUID(), vehicleId: vehicle.id, name: oil.name, status: .onTrack, dueDate: nil, dueMileage: nil,
                description: "No service history recorded.", estimatedCostLow: 0, estimatedCostHigh: 0,
                category: "ai-oil", diyDifficulty: 3
            ))
        }
    }

    /// Repairs maintenance items saved before the schedule math was fixed.
    ///
    /// Cars whose manufacturer publishes no fixed mileages (Acura/Honda Maintenance
    /// Minder etc.) had every item saved as "overdue" with a generic description.
    /// Recompute those from the saved schedule and the baseline service answers.
    private func repairScheduleDerivedItems() {
        let askedCategories: Set<String> = ["oil", "tires", "brakes", "filters", "transmission"]
        var updated = maintenanceItems
        var changed = false

        for index in updated.indices {
            let item = updated[index]
            guard item.category.hasPrefix("ai-"),
                  item.description.contains("no mileage interval found")
                    || item.description.hasPrefix("No service history recorded"),
                  let vehicle = vehicles.first(where: { $0.id == item.vehicleId }),
                  let scheduleItem = oemSchedules[item.vehicleId]?.first(where: { $0.name == item.name })
            else { continue }

            let category = String(item.category.dropFirst("ai-".count))
            let baseline = serviceLogs.first {
                $0.vehicleId == item.vehicleId && $0.shop == "AutoGuard Baseline"
                    && $0.category.rawValue.lowercased() == category
            }
            let baselineKnown = baseline?.notes?.contains("Status: known") == true
            let current = vehicle.mileage

            if baselineKnown, let last = baseline?.mileage, last <= current,
               let interval = scheduleItem.resolvedIntervalMiles, interval > 0 {
                // The user told us roughly when this was last done.
                let nextDue = last + interval
                let remaining = nextDue - current
                if remaining < 0 {
                    updated[index].status = .overdue
                    updated[index].description = "Last done at around \(last.formatted()) miles. Was due at around \(nextDue.formatted()) miles — overdue by about \((-remaining).formatted()) miles."
                } else {
                    updated[index].status = remaining <= max(500, Int(Double(interval) * 0.15)) ? .dueSoon : .onTrack
                    updated[index].description = "Last done at around \(last.formatted()) miles. Next due at around \(nextDue.formatted()) miles (\(remaining.formatted()) miles to go)."
                }
                updated[index].dueMileage = nextDue
            } else {
                let result = MaintenanceScheduleMath.scheduleStatus(
                    for: scheduleItem,
                    currentMileage: current,
                    historyUnknown: askedCategories.contains(category) && !baselineKnown
                )
                updated[index].status = result.status
                updated[index].dueMileage = result.dueMileage
                updated[index].description = result.description
            }
            changed = true
        }

        if changed { maintenanceItems = updated }
    }

    /// Called on logout — wipes all in-memory user data, no files touched.
    func clear() {
        MileageReminderScheduler.cancelAll()
        cloud = nil
        isLookingForSavedData = false
        activeUserId = nil
        vehicles = []
        serviceLogs = []
        documents = []
        maintenanceItems = []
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

    func addVehicle(_ vehicle: Vehicle) {
        var vehicle = vehicle
        // The odometer reading entered when adding the car is the first update.
        if vehicle.mileageUpdatedAt == nil { vehicle.mileageUpdatedAt = .now }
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
        if updated.mileage != vehicles[index].mileage { updated.mileageUpdatedAt = .now }
        vehicles[index] = updated
    }

    func removeVehicle(_ vehicle: Vehicle) {
        vehicles.removeAll { $0.id == vehicle.id }
        serviceLogs.removeAll { $0.vehicleId == vehicle.id }
        maintenanceItems.removeAll { $0.vehicleId == vehicle.id }
        for document in documents where document.vehicleId == vehicle.id {
            VehicleDocumentFiles.delete(document, userId: activeUserId)
        }
        documents.removeAll { $0.vehicleId == vehicle.id }
        oemSchedules.removeValue(forKey: vehicle.id)
        oemSources.removeValue(forKey: vehicle.id)
        lookupTasks.removeValue(forKey: vehicle.id)?.cancel()
        scheduleLookups.removeValue(forKey: vehicle.id)
        if selectedVehicleId == vehicle.id {
            selectedVehicleId = vehicles.first?.id
        }
    }

    func addServiceLog(_ log: ServiceLog) {
        serviceLogs.insert(log, at: 0)
        if let index = vehicles.firstIndex(where: { $0.id == log.vehicleId }) {
            vehicles[index].lastService = log.date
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
    }

    /// Deletes service logs, e.g. every service in a visit.
    func deleteServiceLogs(ids: Set<UUID>) {
        let vehicleIds = Set(serviceLogs.filter { ids.contains($0.id) }.map(\.vehicleId))
        serviceLogs.removeAll { ids.contains($0.id) }
        refreshLastService(for: vehicleIds)
    }

    /// Keeps each vehicle's last-service date in step with its remaining logs.
    private func refreshLastService(for vehicleIds: Set<UUID>) {
        for id in vehicleIds {
            guard let index = vehicles.firstIndex(where: { $0.id == id }) else { continue }
            vehicles[index].lastService = serviceLogs(for: id).first?.date
        }
    }

    /// Store baseline service logs with AI-generated maintenance items and
    /// the raw OEM schedule (used to drive the Service Plan timeline).
    func storeBaselineServiceLogsWithAI(
        _ entries: [ServiceLog],
        items: [MaintenanceItem],
        schedule: [OEMScheduleItemInput] = [],
        sources: [OEMScheduleSource] = [],
        for vehicleId: UUID
    ) {
        serviceLogs.removeAll { $0.vehicleId == vehicleId && $0.shop == "AutoGuard Baseline" }
        serviceLogs.insert(contentsOf: entries, at: 0)
        maintenanceItems.removeAll { $0.vehicleId == vehicleId && ($0.category.hasPrefix("baseline-") || $0.category.hasPrefix("ai-")) }
        maintenanceItems.append(contentsOf: items)
        if !schedule.isEmpty {
            oemSchedules[vehicleId] = schedule
        }
        if !sources.isEmpty {
            oemSources[vehicleId] = sources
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

    func updateMileage(_ mileage: Int, for vehicleId: UUID) {
        guard let index = vehicles.firstIndex(where: { $0.id == vehicleId }) else { return }
        vehicles[index].mileage = mileage
        vehicles[index].mileageUpdatedAt = .now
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
        maintenanceItems = DemoData.maintenanceItems
        oemSchedules = DemoData.oemSchedules
        selectedVehicleId = DemoData.vehicleHondaId
    }

    private func clearDemoData() {
        // Swapping the demo cars back for the user's own isn't a change to sync.
        let sync = cloud
        cloud = nil
        defer { cloud = sync }
        vehicles = loadVehicles() ?? []
        serviceLogs = loadServiceLogs() ?? []
        documents = loadDocuments() ?? []
        maintenanceItems = loadMaintenanceItems() ?? []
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
                catch { print("🗑️ [DeleteAccount] Couldn't remove \(name): \(error)") }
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
        do {
            let data = try JSONEncoder().encode(vehicles)
            try data.write(to: fileURL(for: "autoguard_vehicles"), options: .atomic)
        } catch {
            print("Failed to persist vehicles: \(error)")
        }
    }

    private func persistServiceLogs() {
        do {
            let data = try JSONEncoder().encode(serviceLogs)
            try data.write(to: fileURL(for: "autoguard_service_logs"), options: .atomic)
        } catch {
            print("Failed to persist service logs: \(error)")
        }
    }

    private func persistDocuments() {
        do {
            let data = try JSONEncoder().encode(documents)
            try data.write(to: fileURL(for: "autoguard_documents"), options: .atomic)
        } catch {
            print("Failed to persist documents: \(error)")
        }
    }

    private func loadDocuments() -> [VehicleDocument]? {
        guard activeUserId != nil else { return nil }
        guard let data = try? Data(contentsOf: fileURL(for: "autoguard_documents")) else { return nil }
        return try? JSONDecoder().decode([VehicleDocument].self, from: data)
    }

    private func persistMaintenanceItems() {
        do {
            let data = try JSONEncoder().encode(maintenanceItems)
            try data.write(to: fileURL(for: "autoguard_maintenance_items"), options: .atomic)
        } catch {
            print("Failed to persist maintenance items: \(error)")
        }
    }

    private func loadVehicles() -> [Vehicle]? {
        guard activeUserId != nil else { return nil }
        guard let data = try? Data(contentsOf: fileURL(for: "autoguard_vehicles")) else { return nil }
        return try? JSONDecoder().decode([Vehicle].self, from: data)
    }

    private func loadServiceLogs() -> [ServiceLog]? {
        guard activeUserId != nil else { return nil }
        guard let data = try? Data(contentsOf: fileURL(for: "autoguard_service_logs")) else { return nil }
        // Older versions saved a past service even for questions the owner skipped.
        return (try? JSONDecoder().decode([ServiceLog].self, from: data))?
            .filter { !($0.isBaselineEstimate && $0.notes == "Status: unknown") }
    }

    private func loadMaintenanceItems() -> [MaintenanceItem]? {
        guard activeUserId != nil else { return nil }
        guard let data = try? Data(contentsOf: fileURL(for: "autoguard_maintenance_items")) else { return nil }
        return try? JSONDecoder().decode([MaintenanceItem].self, from: data)
    }

    private func persistOEMSchedules() {
        do {
            let data = try JSONEncoder().encode(oemSchedules)
            try data.write(to: fileURL(for: "autoguard_oem_schedules"), options: .atomic)
        } catch {
            print("Failed to persist OEM schedules: \(error)")
        }
    }

    private func loadOEMSchedules() -> [UUID: [OEMScheduleItemInput]]? {
        guard activeUserId != nil else { return nil }
        guard let data = try? Data(contentsOf: fileURL(for: "autoguard_oem_schedules")) else { return nil }
        return try? JSONDecoder().decode([UUID: [OEMScheduleItemInput]].self, from: data)
    }

    private func persistOEMSources() {
        do {
            let data = try JSONEncoder().encode(oemSources)
            try data.write(to: fileURL(for: "autoguard_oem_sources"), options: .atomic)
        } catch {
            print("Failed to persist OEM sources: \(error)")
        }
    }

    private func persistScheduleLookups() {
        do {
            let data = try JSONEncoder().encode(scheduleLookups)
            try data.write(to: fileURL(for: "autoguard_schedule_lookups"), options: .atomic)
        } catch {
            print("Failed to persist schedule lookups: \(error)")
        }
    }

    private func loadScheduleLookups() -> [UUID: ScheduleLookup]? {
        guard activeUserId != nil else { return nil }
        guard let data = try? Data(contentsOf: fileURL(for: "autoguard_schedule_lookups")) else { return nil }
        return try? JSONDecoder().decode([UUID: ScheduleLookup].self, from: data)
    }

    private func loadOEMSources() -> [UUID: [OEMScheduleSource]]? {
        guard activeUserId != nil else { return nil }
        guard let data = try? Data(contentsOf: fileURL(for: "autoguard_oem_sources")) else { return nil }
        return try? JSONDecoder().decode([UUID: [OEMScheduleSource]].self, from: data)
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
