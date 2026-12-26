import Foundation
import Supabase

/// Mirrors the signed-in user's data to Supabase.
///
/// The app stays local-first: AppState still writes its JSON files and works
/// offline. Each time a list changes, AppState hands CloudSync the old and new
/// values; CloudSync upserts what changed and soft-deletes what was removed.
/// The tables are described in supabase/README.md.
///
/// Two more jobs, run from `AppState.syncNow()` at sign-in and whenever the app
/// comes to the front:
/// - **Full push**: uploads everything saved on the phone, if anything may not
///   have reached the server (data from before this existed, a failed send, or
///   the app being closed mid-send). Deletes that didn't get through are retried.
/// - **Restore**: a phone with no saved cars (new install, new phone) pulls the
///   user's data down. If that fails it stays pending, and is merged in later
///   even if the user has added a car meanwhile.
///
/// Not handled yet: two phones editing at once. The last write wins, and a
/// phone that already had data never pulls from the server.
final class CloudSync {
    let userId: UUID
    private let client = SupabaseManager.client

    /// Operations run one at a time, in order, so a car is saved before its
    /// service logs (the tables require it).
    private var tail: Task<Void, Never>?

    private var waitingOperations = 0
    private var fullPushQueued = false
    /// Something here may not be on the server, and only a full push will fix it.
    private var needsFullPush = false

    init(userId: UUID) {
        self.userId = userId
        needsFullPush = !isInSync
    }

    /// Requests only make sense while this user is the one signed in. Work left over
    /// after a log-out counts as failed, and is sent the next time they sign in.
    private var isSignedIn: Bool { client.auth.currentUser?.id == userId }

    // MARK: - Tables

    enum Table: String, CaseIterable, Codable {
        case vehicles
        case serviceLogs = "service_logs"
        case maintenanceItems = "maintenance_items"
        case documents = "vehicle_documents"
        case oemSchedules = "vehicle_oem_schedules"

        /// Primary key column.
        var idColumn: String { self == .oemSchedules ? "vehicle_id" : "id" }
    }

    static let documentsBucket = "vehicle-documents"

    // MARK: - Change hooks (called from AppState's didSet)

    func vehiclesChanged(from old: [Vehicle], to new: [Vehicle]) {
        let diff = Self.diff(old, new)
        guard !diff.isEmpty else { return }
        let rows = diff.changed.map { VehicleRecord($0, userId: userId) }
        noteDeletes(diff.removedIds, revived: diff.changed.map(\.id), in: .vehicles)
        enqueue { [self] in
            await upsert(rows, into: .vehicles)
            await softDelete(diff.removedIds, from: .vehicles)
        }
    }

    func serviceLogsChanged(from old: [ServiceLog], to new: [ServiceLog]) {
        let diff = Self.diff(old, new)
        guard !diff.isEmpty else { return }
        let rows = diff.changed.map { ServiceLogRecord($0, userId: userId) }
        noteDeletes(diff.removedIds, revived: diff.changed.map(\.id), in: .serviceLogs)
        enqueue { [self] in
            await upsert(rows, into: .serviceLogs)
            await softDelete(diff.removedIds, from: .serviceLogs)
        }
    }

    func maintenanceItemsChanged(from old: [MaintenanceItem], to new: [MaintenanceItem]) {
        let diff = Self.diff(old, new)
        guard !diff.isEmpty else { return }
        let rows = diff.changed.map { MaintenanceItemRecord($0, userId: userId) }
        noteDeletes(diff.removedIds, revived: diff.changed.map(\.id), in: .maintenanceItems)
        enqueue { [self] in
            await upsert(rows, into: .maintenanceItems)
            await softDelete(diff.removedIds, from: .maintenanceItems)
        }
    }

    /// `localFolder` is where AppState keeps this user's document files.
    func documentsChanged(from old: [VehicleDocument], to new: [VehicleDocument], localFolder: URL) {
        let diff = Self.diff(old, new)
        guard !diff.isEmpty else { return }
        let oldById = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Only new documents need their file uploaded; an edit changes the title or category.
        let newFiles = diff.changed.filter { oldById[$0.id] == nil }
        let rows = diff.changed.map { DocumentRecord($0, userId: userId, storagePath: storagePath(for: $0)) }
        noteDeletes(diff.removedIds, revived: diff.changed.map(\.id), in: .documents)
        enqueue { [self] in
            var uploaded: [DocumentRecord] = []
            for row in rows {
                if let document = newFiles.first(where: { $0.id == row.id }) {
                    guard await uploadFile(for: document, from: localFolder) else { continue }
                }
                uploaded.append(row)
            }
            await upsert(uploaded, into: .documents)
            await softDelete(diff.removedIds, from: .documents)
        }
    }

    /// The schedule and its sources share one row per car.
    func oemChanged(
        oldSchedules: [UUID: [OEMScheduleItemInput]], newSchedules: [UUID: [OEMScheduleItemInput]],
        oldSources: [UUID: [OEMScheduleSource]], newSources: [UUID: [OEMScheduleSource]]
    ) {
        let allIds = Set(oldSchedules.keys).union(newSchedules.keys).union(oldSources.keys).union(newSources.keys)
        let changed = allIds.filter { newSchedules[$0] != oldSchedules[$0] || newSources[$0] != oldSources[$0] }
        guard !changed.isEmpty else { return }
        let removed = changed.filter { newSchedules[$0] == nil && newSources[$0] == nil }
        let rows = changed.subtracting(removed).map {
            OEMScheduleRecord(vehicleId: $0, userId: userId, items: newSchedules[$0] ?? [], sources: newSources[$0] ?? [])
        }
        noteDeletes(Set(removed), revived: rows.map(\.vehicleId), in: .oemSchedules)
        enqueue { [self] in
            await upsert(rows, into: .oemSchedules)
            await softDelete(Set(removed), from: .oemSchedules)
        }
    }

    // MARK: - Full push (one-time migration and catch-up)

    /// Everything saved on the phone, for a full push or a restore.
    struct Snapshot {
        var vehicles: [Vehicle]
        var serviceLogs: [ServiceLog]
        var maintenanceItems: [MaintenanceItem]
        var documents: [VehicleDocument]
        var oemSchedules: [UUID: [OEMScheduleItemInput]]
        var oemSources: [UUID: [OEMScheduleSource]]
    }

    /// True while nothing is waiting to be sent and nothing has failed. Starts
    /// false for each user, so the first launch of this build uploads the data
    /// already saved on the phone. It is false while sending, so closing the app
    /// halfway leads to another full push.
    private var isInSync: Bool {
        get { UserDefaults.standard.bool(forKey: "cloudSyncInSync_\(userId.uuidString)") }
        set { UserDefaults.standard.set(newValue, forKey: "cloudSyncInSync_\(userId.uuidString)") }
    }

    /// Uploads everything in `snapshot` if the server may be behind. Upserts are
    /// idempotent, so running it twice does no harm. It never deletes rows the
    /// phone doesn't have (another phone may have added them), apart from
    /// retrying deletes made here.
    func pushAllIfNeeded(_ snapshot: Snapshot, localFolder: URL) {
        guard !fullPushQueued, needsFullPush || (waitingOperations == 0 && !pendingDeletes.isEmpty) else { return }
        fullPushQueued = true
        // The server refuses rows whose car it doesn't have, and one refused row fails its whole batch.
        let cars = Set(snapshot.vehicles.map(\.id))
        enqueue { [self] in
            fullPushQueued = false
            needsFullPush = false // A failure below sets it back.
            await retryPendingDeletes()
            await upsert(snapshot.vehicles.map { VehicleRecord($0, userId: userId) }, into: .vehicles)
            await upsert(snapshot.serviceLogs.filter { cars.contains($0.vehicleId) }
                .map { ServiceLogRecord($0, userId: userId) }, into: .serviceLogs)
            await upsert(snapshot.maintenanceItems.filter { cars.contains($0.vehicleId) }
                .map { MaintenanceItemRecord($0, userId: userId) }, into: .maintenanceItems)

            let oemIds = Set(snapshot.oemSchedules.keys).union(snapshot.oemSources.keys).intersection(cars)
            await upsert(oemIds.map {
                OEMScheduleRecord(vehicleId: $0, userId: userId,
                               items: snapshot.oemSchedules[$0] ?? [], sources: snapshot.oemSources[$0] ?? [])
            }, into: .oemSchedules)

            var documentRows: [DocumentRecord] = []
            for document in snapshot.documents where cars.contains(document.vehicleId) {
                guard await uploadFile(for: document, from: localFolder) else { continue }
                documentRows.append(DocumentRecord(document, userId: userId, storagePath: storagePath(for: document)))
            }
            await upsert(documentRows, into: .documents)
        }
    }

    // MARK: - Restore

    private enum RestoreState: String { case pending, done }

    private var restoreState: RestoreState? {
        get { UserDefaults.standard.string(forKey: "cloudRestore_\(userId.uuidString)").flatMap(RestoreState.init) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: "cloudRestore_\(userId.uuidString)") }
    }

    var needsRestore: Bool { restoreState == .pending }
    var isRestoring = false

    /// Decides once per install whether this phone needs the user's saved data.
    func decideRestore(phoneIsEmpty: Bool) {
        if restoreState == nil { restoreState = phoneIsEmpty ? .pending : .done }
    }

    func markRestored() { restoreState = .done }

    /// The user's rows on the server. `snapshot.documents` is empty: their files
    /// come separately, through `download(_:to:)`.
    func fetchSaved() async throws -> (snapshot: Snapshot, documents: [DocumentRecord]) {
        await tail?.value // Let deletes made on this phone go first.
        guard isSignedIn else { throw URLError(.userAuthenticationRequired) }
        let vehicles: [VehicleRecord] = try await fetch(.vehicles)
        let logs: [ServiceLogRecord] = try await fetch(.serviceLogs)
        let items: [MaintenanceItemRecord] = try await fetch(.maintenanceItems)
        let documents: [DocumentRecord] = try await fetch(.documents)
        let oem: [OEMScheduleRecord] = try await fetch(.oemSchedules)

        // Anything belonging to a deleted car stays behind, and so does anything
        // deleted here that the server hasn't heard about yet.
        let deleted = pendingDeletes
        func kept(_ id: UUID, _ table: Table) -> Bool { deleted[table]?.contains(id) != true }
        let cars = vehicles.filter { kept($0.id, .vehicles) }
        let carIds = Set(cars.map(\.id))
        let schedules = oem.filter { carIds.contains($0.vehicleId) && kept($0.vehicleId, .oemSchedules) }
        return (
            Snapshot(
                vehicles: cars.map(\.vehicle),
                serviceLogs: logs.filter { kept($0.id, .serviceLogs) }.compactMap(\.model).filter { carIds.contains($0.vehicleId) },
                maintenanceItems: items.filter { kept($0.id, .maintenanceItems) }.compactMap(\.model).filter { carIds.contains($0.vehicleId) },
                documents: [],
                oemSchedules: Dictionary(schedules.map { ($0.vehicleId, $0.items) }, uniquingKeysWith: { a, _ in a }),
                oemSources: Dictionary(schedules.map { ($0.vehicleId, $0.sources) }, uniquingKeysWith: { a, _ in a })
            ),
            documents.filter { carIds.contains($0.vehicleId) && kept($0.id, .documents) }
        )
    }

    enum Download {
        case ready(VehicleDocument)
        /// The server has no such file; asking again won't help.
        case gone
        case failed
    }

    func download(_ row: DocumentRecord, to folder: URL) async -> Download {
        guard let document = row.model else { return .gone }
        let destination = folder.appendingPathComponent(document.fileName)
        if FileManager.default.fileExists(atPath: destination.path) { return .ready(document) }
        do {
            let data = try await client.storage.from(Self.documentsBucket).download(path: row.storagePath)
            try data.write(to: destination, options: [.atomic, .completeFileProtection])
            return .ready(document)
        } catch let error as StorageError where error.statusCode == "404" {
            return .gone
        } catch {
            print("CloudSync: download of \(document.fileName) failed: \(error)")
            return .failed
        }
    }

    /// What's on the phone plus what only the server has. The phone wins where both have something.
    static func merge(phone: Snapshot, saved: Snapshot) -> Snapshot {
        func add<Item: Identifiable>(_ extra: [Item], to items: [Item]) -> [Item] {
            let known = Set(items.map(\.id))
            return items + extra.filter { !known.contains($0.id) }
        }
        return Snapshot(
            vehicles: add(saved.vehicles, to: phone.vehicles),
            serviceLogs: add(saved.serviceLogs, to: phone.serviceLogs),
            maintenanceItems: add(saved.maintenanceItems, to: phone.maintenanceItems),
            documents: add(saved.documents, to: phone.documents),
            oemSchedules: phone.oemSchedules.merging(saved.oemSchedules) { mine, _ in mine },
            oemSources: phone.oemSources.merging(saved.oemSources) { mine, _ in mine }
        )
    }

    // MARK: - Plumbing

    private func enqueue(_ operation: @escaping () async -> Void) {
        let previous = tail
        isInSync = false
        waitingOperations += 1
        tail = Task {
            await previous?.value
            await operation()
            waitingOperations -= 1
            if waitingOperations == 0 { isInSync = !needsFullPush }
        }
    }

    private func upsert<Row: Encodable>(_ rows: [Row], into table: Table) async {
        guard !rows.isEmpty else { return }
        guard isSignedIn else { needsFullPush = true; return }
        do {
            try await client.from(table.rawValue)
                .upsert(rows, onConflict: table.idColumn, returning: .minimal)
                .execute()
        } catch {
            print("CloudSync: upsert into \(table.rawValue) failed: \(error)")
            needsFullPush = true
        }
    }

    /// Remembers deletes before they are sent, so closing the app can't lose them.
    private func noteDeletes(_ ids: Set<UUID>, revived: [UUID], in table: Table) {
        var pending = pendingDeletes
        let before = pending[table] ?? []
        let after = before.subtracting(revived).union(ids)
        guard after != before else { return }
        pending[table] = after
        pendingDeletes = pending
    }

    private func softDelete(_ ids: Set<UUID>, from table: Table) async {
        guard !ids.isEmpty, isSignedIn else { return } // Still noted, so it's retried.
        do {
            if table == .documents {
                // Deleted files are removed for good, not kept like the rows.
                let folder = userId.uuidString.lowercased()
                let paths = ids.flatMap { ["\(folder)/\($0.uuidString).jpg", "\(folder)/\($0.uuidString).pdf"] }
                _ = try await client.storage.from(Self.documentsBucket).remove(paths: paths)
            }
            try await client.from(table.rawValue)
                .update(["deleted_at": Date()], returning: .minimal)
                .in(table.idColumn, values: ids.map(\.uuidString))
                .execute()
            var pending = pendingDeletes
            pending[table]?.subtract(ids)
            pendingDeletes = pending
        } catch {
            print("CloudSync: delete from \(table.rawValue) failed: \(error)")
        }
    }

    /// Deletes the server hasn't confirmed, by table.
    private var pendingDeletes: [Table: Set<UUID>] {
        get {
            guard let data = UserDefaults.standard.data(forKey: "cloudSyncPendingDeletes_\(userId.uuidString)"),
                  let decoded = try? JSONDecoder().decode([String: Set<UUID>].self, from: data)
            else { return [:] }
            return Dictionary(uniqueKeysWithValues: decoded.compactMap { key, ids in
                Table(rawValue: key).map { ($0, ids) }
            })
        }
        set {
            let encodable = Dictionary(uniqueKeysWithValues: newValue.filter { !$0.value.isEmpty }.map { ($0.key.rawValue, $0.value) })
            UserDefaults.standard.set(try? JSONEncoder().encode(encodable), forKey: "cloudSyncPendingDeletes_\(userId.uuidString)")
        }
    }

    private func retryPendingDeletes() async {
        let pending = pendingDeletes
        // Children before cars, so nothing is left pointing at a deleted car.
        for table in [Table.serviceLogs, .maintenanceItems, .documents, .oemSchedules, .vehicles] {
            if let ids = pending[table] { await softDelete(ids, from: table) }
        }
    }

    private func fetch<Row: Decodable>(_ table: Table) async throws -> [Row] {
        // RLS already limits rows to this user; the filter keeps the query honest.
        // In pages, because the server returns at most 1,000 rows at a time.
        let page = 500
        var rows: [Row] = []
        while true {
            let response = try await client.from(table.rawValue)
                .select()
                .eq("user_id", value: userId.uuidString)
                .is("deleted_at", value: nil)
                .order(table.idColumn)
                .range(from: rows.count, to: rows.count + page - 1)
                .execute()
            let next = try Self.decoder.decode([Row].self, from: response.data)
            rows += next
            if next.count < page { return rows }
        }
    }

    private func storagePath(for document: VehicleDocument) -> String {
        "\(userId.uuidString.lowercased())/\(document.fileName)"
    }

    /// Uploads a document's file. Returns false if it couldn't be read or sent.
    private func uploadFile(for document: VehicleDocument, from folder: URL) async -> Bool {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(document.fileName)) else {
            return false // No file on this phone; nothing to send.
        }
        guard isSignedIn else { needsFullPush = true; return false }
        do {
            _ = try await client.storage.from(Self.documentsBucket).upload(
                storagePath(for: document),
                data: data,
                options: FileOptions(contentType: document.kind == .pdf ? "application/pdf" : "image/jpeg", upsert: true)
            )
            return true
        } catch {
            print("CloudSync: upload of \(document.fileName) failed: \(error)")
            needsFullPush = true
            return false
        }
    }

    struct Diff<Item: Identifiable> where Item.ID == UUID {
        var changed: [Item]
        var removedIds: Set<UUID>
        var isEmpty: Bool { changed.isEmpty && removedIds.isEmpty }
    }

    /// Items added or edited, and ids removed, between two versions of a list.
    static func diff<Item: Identifiable & Hashable>(_ old: [Item], _ new: [Item]) -> Diff<Item> where Item.ID == UUID {
        let oldById = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let newIds = Set(new.map(\.id))
        return Diff(
            changed: new.filter { oldById[$0.id] != $0 },
            removedIds: Set(oldById.keys).subtracting(newIds)
        )
    }

    /// Postgres sends timestamps with microseconds ("2026-12-13T01:14:42.123456+00:00").
    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = parseTimestamp(string) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Bad date: \(string)")
        }
        return decoder
    }()

    static func parseTimestamp(_ string: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: string) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: string) { return date }
        // ISO8601DateFormatter wants at most 3 fraction digits: drop the rest.
        if let dot = string.firstIndex(of: "."),
           let zone = string[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) {
            let fraction = string[string.index(after: dot)..<zone].prefix(3)
            return withFraction.date(from: String(string[..<dot]) + "." + fraction + String(string[zone...]))
        }
        return nil
    }
}

// MARK: - Records
//
// One struct per table, with snake_case columns. Every column is always sent
// (nil as null), because a bulk upsert needs the same keys in every row.

struct VehicleRecord: Codable {
    let id: UUID
    let userId: UUID
    let year: Int
    let make: String
    let model: String
    let trim: String?
    let mileage: Int
    let color: String
    let vin: String?
    let healthScore: Int
    let lastService: Date?
    let nextService: Date?
    let maintenanceCurrent: Int
    let maintenanceTotal: Int
    let usage: [String]
    let conditions: [String]
    let annualMileage: String?
    let mileageUpdatedAt: Date?
    let bodyStyle: String?
    let engine: String?
    /// Sent as null so that adding a car again revives a soft-deleted row.
    var deletedAt: Date? = nil

    enum CodingKeys: String, CodingKey {
        case id, year, make, model, trim, mileage, color, vin, usage, conditions, engine
        case userId = "user_id"
        case healthScore = "health_score"
        case lastService = "last_service"
        case nextService = "next_service"
        case maintenanceCurrent = "maintenance_current"
        case maintenanceTotal = "maintenance_total"
        case annualMileage = "annual_mileage"
        case mileageUpdatedAt = "mileage_updated_at"
        case bodyStyle = "body_style"
        case deletedAt = "deleted_at"
    }

    init(_ v: Vehicle, userId: UUID) {
        id = v.id; self.userId = userId; year = v.year; make = v.make; model = v.model; trim = v.trim
        mileage = v.mileage; color = v.color; vin = v.vin; healthScore = v.healthScore
        lastService = v.lastService; nextService = v.nextService
        maintenanceCurrent = v.maintenanceCurrent; maintenanceTotal = v.maintenanceTotal
        usage = v.usage; conditions = v.conditions; annualMileage = v.annualMileage
        mileageUpdatedAt = v.mileageUpdatedAt; bodyStyle = v.bodyStyle; engine = v.engine
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        userId = try c.decode(UUID.self, forKey: .userId)
        year = try c.decode(Int.self, forKey: .year)
        make = try c.decode(String.self, forKey: .make)
        model = try c.decode(String.self, forKey: .model)
        trim = try c.decodeIfPresent(String.self, forKey: .trim)
        mileage = try c.decodeIfPresent(Int.self, forKey: .mileage) ?? 0
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? "Unknown"
        vin = try c.decodeIfPresent(String.self, forKey: .vin)
        healthScore = try c.decodeIfPresent(Int.self, forKey: .healthScore) ?? 100
        lastService = try c.decodeIfPresent(Date.self, forKey: .lastService)
        nextService = try c.decodeIfPresent(Date.self, forKey: .nextService)
        maintenanceCurrent = try c.decodeIfPresent(Int.self, forKey: .maintenanceCurrent) ?? 0
        maintenanceTotal = try c.decodeIfPresent(Int.self, forKey: .maintenanceTotal) ?? 0
        usage = try c.decodeIfPresent([String].self, forKey: .usage) ?? []
        conditions = try c.decodeIfPresent([String].self, forKey: .conditions) ?? []
        annualMileage = try c.decodeIfPresent(String.self, forKey: .annualMileage)
        mileageUpdatedAt = try c.decodeIfPresent(Date.self, forKey: .mileageUpdatedAt)
        bodyStyle = try c.decodeIfPresent(String.self, forKey: .bodyStyle)
        engine = try c.decodeIfPresent(String.self, forKey: .engine)
        deletedAt = try c.decodeIfPresent(Date.self, forKey: .deletedAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(userId, forKey: .userId)
        try c.encode(year, forKey: .year); try c.encode(make, forKey: .make); try c.encode(model, forKey: .model)
        try c.encode(trim, forKey: .trim); try c.encode(mileage, forKey: .mileage); try c.encode(color, forKey: .color)
        try c.encode(vin, forKey: .vin); try c.encode(healthScore, forKey: .healthScore)
        try c.encode(lastService, forKey: .lastService); try c.encode(nextService, forKey: .nextService)
        try c.encode(maintenanceCurrent, forKey: .maintenanceCurrent); try c.encode(maintenanceTotal, forKey: .maintenanceTotal)
        try c.encode(usage, forKey: .usage); try c.encode(conditions, forKey: .conditions)
        try c.encode(annualMileage, forKey: .annualMileage); try c.encode(mileageUpdatedAt, forKey: .mileageUpdatedAt)
        try c.encode(bodyStyle, forKey: .bodyStyle); try c.encode(engine, forKey: .engine); try c.encode(deletedAt, forKey: .deletedAt)
    }

    var vehicle: Vehicle {
        Vehicle(
            id: id, year: year, make: make, model: model, trim: trim, mileage: mileage, color: color,
            vin: vin, healthScore: healthScore, lastService: lastService, nextService: nextService,
            maintenanceCurrent: maintenanceCurrent, maintenanceTotal: maintenanceTotal,
            usage: usage, conditions: conditions, annualMileage: annualMileage,
            mileageUpdatedAt: mileageUpdatedAt, bodyStyle: bodyStyle, engine: engine
        )
    }
}

struct ServiceLogRecord: Codable {
    let id: UUID
    let userId: UUID
    let vehicleId: UUID?
    let name: String
    let serviceDate: Date
    let mileage: Int
    /// The table keeps cost as text ("49.99"); older rows may have a "$" or nothing.
    let cost: String?
    let shop: String?
    let notes: String?
    let category: String?
    let receiptDocumentId: UUID?
    var deletedAt: Date? = nil

    enum CodingKeys: String, CodingKey {
        case id, name, mileage, cost, shop, notes, category
        case userId = "user_id"
        case vehicleId = "vehicle_id"
        case serviceDate = "date"
        case receiptDocumentId = "receipt_document_id"
        case deletedAt = "deleted_at"
    }

    init(_ log: ServiceLog, userId: UUID) {
        id = log.id; self.userId = userId; vehicleId = log.vehicleId; name = log.name
        serviceDate = log.date; mileage = log.mileage; cost = String(log.cost)
        shop = log.shop; notes = log.notes; category = log.category.rawValue
        receiptDocumentId = log.receiptDocumentId
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(userId, forKey: .userId); try c.encode(vehicleId, forKey: .vehicleId)
        try c.encode(name, forKey: .name); try c.encode(serviceDate, forKey: .serviceDate)
        try c.encode(mileage, forKey: .mileage); try c.encode(cost, forKey: .cost)
        try c.encode(shop, forKey: .shop); try c.encode(notes, forKey: .notes)
        try c.encode(receiptDocumentId, forKey: .receiptDocumentId)
        try c.encode(category, forKey: .category); try c.encode(deletedAt, forKey: .deletedAt)
    }

    var model: ServiceLog? {
        guard let vehicleId else { return nil }
        return ServiceLog(
            id: id, vehicleId: vehicleId, name: name, date: serviceDate, mileage: mileage,
            cost: Double((cost ?? "").filter { $0.isNumber || $0 == "." }) ?? 0,
            shop: shop, notes: notes, category: category.flatMap(ServiceCategory.init) ?? .other,
            receiptDocumentId: receiptDocumentId
        )
    }
}

struct MaintenanceItemRecord: Codable {
    let id: UUID
    let userId: UUID
    let vehicleId: UUID
    let name: String
    let status: String
    let dueDate: Date?
    let dueMileage: Int?
    let description: String?
    let estimatedCostLow: Double?
    let estimatedCostHigh: Double?
    let category: String?
    let diyDifficulty: Int?
    var deletedAt: Date? = nil

    enum CodingKeys: String, CodingKey {
        case id, name, status, description, category
        case userId = "user_id"
        case vehicleId = "vehicle_id"
        case dueDate = "due_date"
        case dueMileage = "due_mileage"
        case estimatedCostLow = "estimated_cost_low"
        case estimatedCostHigh = "estimated_cost_high"
        case diyDifficulty = "diy_difficulty"
        case deletedAt = "deleted_at"
    }

    init(_ item: MaintenanceItem, userId: UUID) {
        id = item.id; self.userId = userId; vehicleId = item.vehicleId; name = item.name
        status = item.status.rawValue; dueDate = item.dueDate; dueMileage = item.dueMileage
        description = item.description; estimatedCostLow = item.estimatedCostLow
        estimatedCostHigh = item.estimatedCostHigh; category = item.category
        diyDifficulty = min(max(item.diyDifficulty, 1), 5)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(userId, forKey: .userId); try c.encode(vehicleId, forKey: .vehicleId)
        try c.encode(name, forKey: .name); try c.encode(status, forKey: .status)
        try c.encode(dueDate, forKey: .dueDate); try c.encode(dueMileage, forKey: .dueMileage)
        try c.encode(description, forKey: .description)
        try c.encode(estimatedCostLow, forKey: .estimatedCostLow); try c.encode(estimatedCostHigh, forKey: .estimatedCostHigh)
        try c.encode(category, forKey: .category); try c.encode(diyDifficulty, forKey: .diyDifficulty)
        try c.encode(deletedAt, forKey: .deletedAt)
    }

    var model: MaintenanceItem? {
        guard let status = MaintenanceStatus(rawValue: status) else { return nil }
        return MaintenanceItem(
            id: id, vehicleId: vehicleId, name: name, status: status, dueDate: dueDate, dueMileage: dueMileage,
            description: description ?? "", estimatedCostLow: estimatedCostLow ?? 0, estimatedCostHigh: estimatedCostHigh ?? 0,
            category: category ?? "", diyDifficulty: diyDifficulty ?? 1
        )
    }
}

struct DocumentRecord: Codable {
    let id: UUID
    let userId: UUID
    let vehicleId: UUID
    let title: String
    let category: String
    let kind: String
    let fileName: String
    let storagePath: String
    let addedAt: Date
    var deletedAt: Date? = nil

    enum CodingKeys: String, CodingKey {
        case id, title, category, kind
        case userId = "user_id"
        case vehicleId = "vehicle_id"
        case fileName = "file_name"
        case storagePath = "storage_path"
        case addedAt = "added_at"
        case deletedAt = "deleted_at"
    }

    init(_ document: VehicleDocument, userId: UUID, storagePath: String) {
        id = document.id; self.userId = userId; vehicleId = document.vehicleId; title = document.title
        category = document.category.rawValue; kind = document.kind.rawValue
        fileName = document.fileName; self.storagePath = storagePath; addedAt = document.addedAt
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(userId, forKey: .userId); try c.encode(vehicleId, forKey: .vehicleId)
        try c.encode(title, forKey: .title); try c.encode(category, forKey: .category); try c.encode(kind, forKey: .kind)
        try c.encode(fileName, forKey: .fileName); try c.encode(storagePath, forKey: .storagePath)
        try c.encode(addedAt, forKey: .addedAt); try c.encode(deletedAt, forKey: .deletedAt)
    }

    var model: VehicleDocument? {
        guard let kind = VehicleDocument.Kind(rawValue: kind) else { return nil }
        return VehicleDocument(
            id: id, vehicleId: vehicleId, title: title,
            category: DocumentCategory(rawValue: category) ?? .other,
            kind: kind, fileName: fileName, addedAt: addedAt
        )
    }
}

struct OEMScheduleRecord: Codable {
    let vehicleId: UUID
    let userId: UUID
    let items: [OEMScheduleItemInput]
    let sources: [OEMScheduleSource]
    var deletedAt: Date? = nil

    enum CodingKeys: String, CodingKey {
        case items, sources
        case vehicleId = "vehicle_id"
        case userId = "user_id"
        case deletedAt = "deleted_at"
    }

    init(vehicleId: UUID, userId: UUID, items: [OEMScheduleItemInput], sources: [OEMScheduleSource]) {
        self.vehicleId = vehicleId; self.userId = userId; self.items = items; self.sources = sources
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(vehicleId, forKey: .vehicleId); try c.encode(userId, forKey: .userId)
        try c.encode(items, forKey: .items); try c.encode(sources, forKey: .sources)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}
