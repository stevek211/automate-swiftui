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
    // from Perplexity. Keyed by vehicle.id. Drives the Service Plan timeline.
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

    func maintenanceItems(for vehicleId: UUID) -> [MaintenanceItem] {
        maintenanceItems.filter { $0.vehicleId == vehicleId }
    }

    func overdueItems(for vehicleId: UUID) -> [MaintenanceItem] {
        maintenanceItems(for: vehicleId).filter { $0.status == .overdue }
    }

    func dueSoonItems(for vehicleId: UUID) -> [MaintenanceItem] {
        maintenanceItems(for: vehicleId).filter { $0.status == .dueSoon }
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
        cloud = nil
        activeUserId = userId

        // Load this user's persisted data (empty arrays if new user)
        vehicles = loadVehicles() ?? []
        serviceLogs = loadServiceLogs() ?? []
        documents = loadDocuments() ?? []
        maintenanceItems = loadMaintenanceItems() ?? []
        oemSchedules = loadOEMSchedules() ?? [:]
        oemSources = loadOEMSources() ?? [:]

        // Restore this user's selected vehicle
        if let savedId = UserDefaults.standard.string(forKey: "selectedVehicleId_\(userId.uuidString)"),
           let uuid = UUID(uuidString: savedId),
           vehicles.contains(where: { $0.id == uuid }) {
            selectedVehicleId = uuid
        } else {
            selectedVehicleId = vehicles.first?.id
        }

        guard syncToCloud else {
            repairScheduleDerivedItems()
            backfillBodyStyles()
            return
        }
        let sync = CloudSync(userId: userId)
        cloud = sync
        if vehicles.isEmpty {
            // New phone or reinstall: bring the user's data down from Supabase.
            Task { await restoreFromCloud(sync) }
        } else {
            // First run of this build (moves data saved before cloud sync
            // existed), or the last push failed: send everything up. Queued
            // before the repairs below so the cars reach the server first.
            sync.pushAllIfNeeded(localSnapshot, localFolder: VehicleDocumentFiles.folder(for: userId))
        }
        repairScheduleDerivedItems()
        backfillBodyStyles()
    }

    private var localSnapshot: CloudSync.Snapshot {
        CloudSync.Snapshot(
            vehicles: vehicles, serviceLogs: serviceLogs, maintenanceItems: maintenanceItems,
            documents: documents, oemSchedules: oemSchedules, oemSources: oemSources
        )
    }

    private func restoreFromCloud(_ sync: CloudSync) async {
        let folder = VehicleDocumentFiles.folder(for: sync.userId)
        guard let snapshot = await sync.fetchAll(localFolder: folder) else {
            // Nothing on the server yet. Push any local rows (e.g. documents of
            // a car that was removed) so nothing saved here is missed.
            sync.pushAllIfNeeded(localSnapshot, localFolder: folder)
            return
        }
        // The user may have logged out, switched accounts, added a car or opened
        // the demo while this ran; then leave things as they are.
        guard cloud === sync, activeUserId == sync.userId, !isDemo, vehicles.isEmpty else { return }

        cloud = nil // Don't send what just came down straight back up.
        vehicles = snapshot.vehicles
        serviceLogs = snapshot.serviceLogs
        maintenanceItems = snapshot.maintenanceItems
        documents = snapshot.documents
        oemSchedules = snapshot.oemSchedules
        oemSources = snapshot.oemSources
        cloud = sync
        if selectedVehicleId == nil { selectedVehicleId = vehicles.first?.id }
        // Someone with cars on the server has been through onboarding.
        if !hasCompletedOnboarding { hasCompletedOnboarding = true }
        cloudRestoreCount += 1
    }

    /// Goes up each time the user's data is restored from Supabase, so the
    /// root view can leave onboarding.
    private(set) var cloudRestoreCount = 0

    /// Cars saved before body style was stored get it from their VIN, so the
    /// stock photo shows the right body (a C-Class sedan, not the convertible).
    private func backfillBodyStyles() {
        // Normalize raw NHTSA classes ("Sedan/Saloon") saved by an earlier build.
        for index in vehicles.indices {
            if let style = vehicles[index].bodyStyle, !Vehicle.bodyStyleOptions.contains(style) {
                vehicles[index].bodyStyle = Vehicle.bodyStyle(fromNHTSA: style)
            }
        }
        let missing = vehicles.filter { $0.bodyStyle == nil && ($0.vin?.count ?? 0) == 17 }
        guard !missing.isEmpty else { return }
        Task {
            for vehicle in missing {
                guard let vin = vehicle.vin,
                      let decoded = try? await NHTSAVINService.decodeVIN(vin),
                      let body = Vehicle.bodyStyle(fromNHTSA: decoded.bodyClass),
                      let index = vehicles.firstIndex(where: { $0.id == vehicle.id })
                else { continue }
                vehicles[index].bodyStyle = body
            }
        }
    }

    /// Repairs maintenance items saved before the schedule math was fixed.
    ///
    /// Cars whose manufacturer publishes no fixed mileages (Acura/Honda Maintenance
    /// Minder etc.) had every item saved as "overdue" with a generic description.
    /// Recompute those from the saved schedule and the baseline service answers.
    private func repairScheduleDerivedItems() {
        let askedCategories: Set<String> = ["oil", "tires", "brakes", "filters", "battery", "transmission"]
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
                    historyUnknown: baseline != nil ? !baselineKnown : false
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
        activeUserId = nil
        vehicles = []
        serviceLogs = []
        documents = []
        maintenanceItems = []
        oemSchedules = [:]
        oemSources = [:]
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

    /// Store baseline service entries from onboarding setup.
    /// Also generates maintenance items for skipped/unknown entries.
    func storeBaselineServiceLogs(_ entries: [ServiceLog], for vehicleId: UUID) {
        serviceLogs.removeAll { log in
            log.vehicleId == vehicleId && log.shop == "AutoGuard Baseline"
        }
        serviceLogs.insert(contentsOf: entries, at: 0)

        // Remove any existing baseline maintenance items for this vehicle
        maintenanceItems.removeAll { $0.vehicleId == vehicleId && $0.category.hasPrefix("baseline-") }

        // Generate "needs attention" items for skipped/unknown entries
        for entry in entries {
            let isUnknown = entry.notes?.contains("Status: unknown") == true
            guard isUnknown else { continue }

            let (name, description, _) = baselineAttentionInfo(for: entry.category)
            let item = MaintenanceItem(
                id: UUID(),
                vehicleId: vehicleId,
                name: name,
                status: .overdue,
                dueDate: nil,
                dueMileage: nil,
                description: description,
                estimatedCostLow: 0,
                estimatedCostHigh: 0,
                category: "baseline-\(entry.category.rawValue)",
                diyDifficulty: 1
            )
            maintenanceItems.append(item)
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
    /// `-refreshSchedule` launch flag: re-runs the schedule lookup for a car (ignoring the
    /// cache) and replaces its schedule, sources and AI items. Service history is kept.
    func debugRefreshSchedule(for vehicleId: UUID) async {
        guard let vehicle = vehicles.first(where: { $0.id == vehicleId }) else { return }
        _ = AIMaintenanceAnalyzer.clearCache()
        do {
            let result = try await AIMaintenanceAnalyzer.analyze(
                vehicle: vehicle, answers: [:], oilMileage: "", brakeMileage: ""
            )
            maintenanceItems.removeAll { $0.vehicleId == vehicleId && $0.category.hasPrefix("ai-") }
            maintenanceItems.append(contentsOf: result.items)
            oemSchedules[vehicleId] = result.schedule
            oemSources[vehicleId] = result.sources
            print("🔧 [Debug] Refreshed schedule: \(result.schedule.count) items")
        } catch {
            print("🔧 [Debug] Schedule refresh failed: \(error)")
        }
    }
    #endif

    /// Returns (name, description, category) for a skipped baseline service category.
    private func baselineAttentionInfo(for category: ServiceCategory) -> (String, String, String) {
        switch category {
        case .oil:
            return (
                "Oil Change",
                "Since you weren't sure when your last oil change was, check your dipstick and oil level before your next drive.",
                "baseline-oil"
            )
        case .tires:
            return (
                "Tire Rotation",
                "Since tire rotation timing is unclear, ask your shop to inspect wear pattern before recommending new tires.",
                "baseline-tires"
            )
        case .brakes:
            return (
                "Brake Pads",
                "Since brake pad history is unknown, request a pad thickness measurement before approving brake work.",
                "baseline-brakes"
            )
        case .filters:
            return (
                "Engine Air Filter",
                "Since air filter status is unclear, ask the shop to show the filter condition before replacing it.",
                "baseline-filters"
            )
        case .battery:
            return (
                "Battery",
                "Since battery age is unknown, get a quick battery health test so you can avoid an unnecessary replacement.",
                "baseline-battery"
            )
        default:
            return (
                category.rawValue,
                "Service history is unknown. Have this checked at your next visit.",
                "baseline-\(category.rawValue)"
            )
        }
    }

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
    }

    // MARK: - Persistence (scoped to activeUserId)

    private static let docsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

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
        return try? JSONDecoder().decode([ServiceLog].self, from: data)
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
