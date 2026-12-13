import Foundation
import Supabase

/// Mirrors the signed-in user's data to Supabase.
///
/// The app stays local-first: AppState still writes its JSON files and works
/// offline. Each time a list changes, AppState hands CloudSync the old and new
/// values; CloudSync upserts what changed and soft-deletes what was removed.
/// The tables are in supabase/migrations/20261213000000_user_data.sql.
///
/// Three more jobs, run from `AppState.configure(for:)`:
/// - **Restore**: a phone with no saved cars (new install, new phone) pulls the
///   user's data down from Supabase, document files included.
/// - **Full push**: uploads everything saved on the phone. Runs once per user
///   to move data saved before this existed, and again after any failed push
///   (e.g. offline), so the server catches up.
/// - **Pending deletes**: deletes that failed are kept and retried.
///
/// Not handled yet: two phones editing at once. The last write wins, and a
/// phone that already has data never pulls from the server.
final class CloudSync {
    let userId: UUID
    private let client = SupabaseManager.client

    /// Operations run one at a time, in order, so a car is saved before its
    /// service logs (the tables require it).
    private var tail: Task<Void, Never>?

    init(userId: UUID) {
        self.userId = userId
    }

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
        let rows = diff.changed.map { VehicleRow($0, userId: userId) }
        enqueue { [self] in
            await upsert(rows, into: .vehicles)
            await softDelete(diff.removedIds, from: .vehicles)
        }
    }

    func serviceLogsChanged(from old: [ServiceLog], to new: [ServiceLog]) {
        let diff = Self.diff(old, new)
        let rows = diff.changed.map { ServiceLogRow($0, userId: userId) }
        enqueue { [self] in
            await upsert(rows, into: .serviceLogs)
            await softDelete(diff.removedIds, from: .serviceLogs)
        }
    }

    func maintenanceItemsChanged(from old: [MaintenanceItem], to new: [MaintenanceItem]) {
        let diff = Self.diff(old, new)
        let rows = diff.changed.map { MaintenanceItemRow($0, userId: userId) }
        enqueue { [self] in
            await upsert(rows, into: .maintenanceItems)
            await softDelete(diff.removedIds, from: .maintenanceItems)
        }
    }

    /// `localFolder` is where AppState keeps this user's document files.
    func documentsChanged(from old: [VehicleDocument], to new: [VehicleDocument], localFolder: URL) {
        let diff = Self.diff(old, new)
        let oldById = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Only new documents need their file uploaded; an edit changes the title or category.
        let newFiles = diff.changed.filter { oldById[$0.id] == nil }
        let removedPaths = diff.removedIds.compactMap { oldById[$0] }.map(storagePath(for:))
        let rows = diff.changed.map { DocumentRow($0, userId: userId, storagePath: storagePath(for: $0)) }
        enqueue { [self] in
            var uploaded: [DocumentRow] = []
            for row in rows {
                if let document = newFiles.first(where: { $0.id == row.id }) {
                    guard await uploadFile(for: document, from: localFolder) else { continue }
                }
                uploaded.append(row)
            }
            await upsert(uploaded, into: .documents)
            await softDelete(diff.removedIds, from: .documents)
            if !removedPaths.isEmpty {
                // GUESS: files of deleted documents are removed right away. Keep
                // them instead if deleted documents should be recoverable.
                _ = try? await client.storage.from(Self.documentsBucket).remove(paths: removedPaths)
            }
        }
    }

    /// The schedule and its sources share one row per car.
    func oemChanged(
        oldSchedules: [UUID: [OEMScheduleItemInput]], newSchedules: [UUID: [OEMScheduleItemInput]],
        oldSources: [UUID: [OEMScheduleSource]], newSources: [UUID: [OEMScheduleSource]]
    ) {
        let allIds = Set(oldSchedules.keys).union(newSchedules.keys).union(oldSources.keys).union(newSources.keys)
        let changed = allIds.filter { newSchedules[$0] != oldSchedules[$0] || newSources[$0] != oldSources[$0] }
        let removed = changed.filter { newSchedules[$0] == nil && newSources[$0] == nil }
        let rows = changed.subtracting(removed).map {
            OEMScheduleRow(vehicleId: $0, userId: userId, items: newSchedules[$0] ?? [], sources: newSources[$0] ?? [])
        }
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

    /// True once every local row has reached the server since the last failure.
    /// Starts false for each user, so the first launch of this build migrates
    /// the data saved on the phone.
    private var isInSync: Bool {
        get { UserDefaults.standard.bool(forKey: "cloudSyncInSync_\(userId.uuidString)") }
        set { UserDefaults.standard.set(newValue, forKey: "cloudSyncInSync_\(userId.uuidString)") }
    }

    /// Uploads everything in `snapshot` if the server may be behind. Upserts are
    /// idempotent, so running it twice does no harm. It never deletes rows the
    /// phone doesn't have (another phone may have added them), apart from
    /// retrying deletes that failed here.
    func pushAllIfNeeded(_ snapshot: Snapshot, localFolder: URL) {
        guard !isInSync || !pendingDeletes.isEmpty else { return }
        isInSync = true // A failure below sets it back to false.
        enqueue { [self] in
            await retryPendingDeletes()
            await upsert(snapshot.vehicles.map { VehicleRow($0, userId: userId) }, into: .vehicles)
            await upsert(snapshot.serviceLogs.map { ServiceLogRow($0, userId: userId) }, into: .serviceLogs)
            await upsert(snapshot.maintenanceItems.map { MaintenanceItemRow($0, userId: userId) }, into: .maintenanceItems)

            let oemIds = Set(snapshot.oemSchedules.keys).union(snapshot.oemSources.keys)
            await upsert(oemIds.map {
                OEMScheduleRow(vehicleId: $0, userId: userId,
                               items: snapshot.oemSchedules[$0] ?? [], sources: snapshot.oemSources[$0] ?? [])
            }, into: .oemSchedules)

            var documentRows: [DocumentRow] = []
            for document in snapshot.documents {
                guard await uploadFile(for: document, from: localFolder) else { continue }
                documentRows.append(DocumentRow(document, userId: userId, storagePath: storagePath(for: document)))
            }
            await upsert(documentRows, into: .documents)
        }
    }

    // MARK: - Restore

    /// Downloads the user's data from Supabase, document files included into
    /// `localFolder`. Returns nil if the server has no cars for this user or
    /// can't be reached.
    func fetchAll(localFolder: URL) async -> Snapshot? {
        await tail?.value
        do {
            let vehicles: [VehicleRow] = try await fetch(.vehicles)
            guard !vehicles.isEmpty else { return nil }
            let logs: [ServiceLogRow] = try await fetch(.serviceLogs)
            let items: [MaintenanceItemRow] = try await fetch(.maintenanceItems)
            let documentRows: [DocumentRow] = try await fetch(.documents)
            let oem: [OEMScheduleRow] = try await fetch(.oemSchedules)

            var documents: [VehicleDocument] = []
            for row in documentRows {
                guard let document = row.model else { continue }
                let destination = localFolder.appendingPathComponent(document.fileName)
                if !FileManager.default.fileExists(atPath: destination.path) {
                    guard let data = try? await client.storage.from(Self.documentsBucket).download(path: row.storagePath),
                          (try? data.write(to: destination, options: [.atomic, .completeFileProtection])) != nil
                    else { continue }
                }
                documents.append(document)
            }

            // What came from the server is on the server; no need to push it back.
            isInSync = true
            return Snapshot(
                vehicles: vehicles.map(\.vehicle),
                serviceLogs: logs.compactMap(\.model),
                maintenanceItems: items.compactMap(\.model),
                documents: documents,
                oemSchedules: Dictionary(oem.map { ($0.vehicleId, $0.items) }, uniquingKeysWith: { a, _ in a }),
                oemSources: Dictionary(oem.map { ($0.vehicleId, $0.sources) }, uniquingKeysWith: { a, _ in a })
            )
        } catch {
            print("CloudSync: restore failed: \(error)")
            return nil
        }
    }

    // MARK: - Plumbing

    private func enqueue(_ operation: @escaping () async -> Void) {
        let previous = tail
        tail = Task {
            await previous?.value
            await operation()
        }
    }

    private func upsert<Row: Encodable>(_ rows: [Row], into table: Table) async {
        guard !rows.isEmpty else { return }
        do {
            try await client.from(table.rawValue)
                .upsert(rows, onConflict: table.idColumn, returning: .minimal)
                .execute()
        } catch {
            print("CloudSync: upsert into \(table.rawValue) failed: \(error)")
            isInSync = false
        }
    }

    private func softDelete(_ ids: Set<UUID>, from table: Table) async {
        guard !ids.isEmpty else { return }
        do {
            try await client.from(table.rawValue)
                .update(["deleted_at": Date()], returning: .minimal)
                .in(table.idColumn, values: ids.map(\.uuidString))
                .execute()
        } catch {
            print("CloudSync: delete from \(table.rawValue) failed: \(error)")
            var pending = pendingDeletes
            pending[table, default: []].formUnion(ids)
            pendingDeletes = pending
        }
    }

    /// Deletes that failed, by table, retried on the next launch.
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
        pendingDeletes = [:]
        // Children before cars, so nothing is left pointing at a deleted car.
        for table in [Table.serviceLogs, .maintenanceItems, .documents, .oemSchedules, .vehicles] {
            if let ids = pending[table] { await softDelete(ids, from: table) }
        }
    }

    private func fetch<Row: Decodable>(_ table: Table) async throws -> [Row] {
        // RLS already limits rows to this user; the filter keeps the query honest.
        let response = try await client.from(table.rawValue)
            .select()
            .eq("user_id", value: userId.uuidString)
            .is("deleted_at", value: nil)
            .execute()
        return try Self.decoder.decode([Row].self, from: response.data)
    }

    private func storagePath(for document: VehicleDocument) -> String {
        "\(userId.uuidString.lowercased())/\(document.fileName)"
    }

    /// Uploads a document's file. Returns false if it couldn't be read or sent.
    private func uploadFile(for document: VehicleDocument, from folder: URL) async -> Bool {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(document.fileName)) else {
            return false // No file on this phone; nothing to send.
        }
        do {
            _ = try await client.storage.from(Self.documentsBucket).upload(
                storagePath(for: document),
                data: data,
                options: FileOptions(contentType: document.kind == .pdf ? "application/pdf" : "image/jpeg", upsert: true)
            )
            return true
        } catch {
            print("CloudSync: upload of \(document.fileName) failed: \(error)")
            isInSync = false
            return false
        }
    }

    struct Diff<Item: Identifiable> where Item.ID == UUID {
        var changed: [Item]
        var removedIds: Set<UUID>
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

// MARK: - Rows
//
// One struct per table, with snake_case columns. Every column is always sent
// (nil as null), because a bulk upsert needs the same keys in every row.

struct VehicleRow: Codable {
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
    /// Sent as null so that adding a car again revives a soft-deleted row.
    var deletedAt: Date? = nil

    enum CodingKeys: String, CodingKey {
        case id, year, make, model, trim, mileage, color, vin, usage, conditions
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
        mileageUpdatedAt = v.mileageUpdatedAt; bodyStyle = v.bodyStyle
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
        try c.encode(bodyStyle, forKey: .bodyStyle); try c.encode(deletedAt, forKey: .deletedAt)
    }

    var vehicle: Vehicle {
        Vehicle(
            id: id, year: year, make: make, model: model, trim: trim, mileage: mileage, color: color,
            vin: vin, healthScore: healthScore, lastService: lastService, nextService: nextService,
            maintenanceCurrent: maintenanceCurrent, maintenanceTotal: maintenanceTotal,
            usage: usage, conditions: conditions, annualMileage: annualMileage,
            mileageUpdatedAt: mileageUpdatedAt, bodyStyle: bodyStyle
        )
    }
}

struct ServiceLogRow: Codable {
    let id: UUID
    let userId: UUID
    let vehicleId: UUID
    let name: String
    let serviceDate: Date
    let mileage: Int
    let cost: Double
    let shop: String?
    let notes: String?
    let category: String
    var deletedAt: Date? = nil

    enum CodingKeys: String, CodingKey {
        case id, name, mileage, cost, shop, notes, category
        case userId = "user_id"
        case vehicleId = "vehicle_id"
        case serviceDate = "service_date"
        case deletedAt = "deleted_at"
    }

    init(_ log: ServiceLog, userId: UUID) {
        id = log.id; self.userId = userId; vehicleId = log.vehicleId; name = log.name
        serviceDate = log.date; mileage = log.mileage; cost = log.cost
        shop = log.shop; notes = log.notes; category = log.category.rawValue
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(userId, forKey: .userId); try c.encode(vehicleId, forKey: .vehicleId)
        try c.encode(name, forKey: .name); try c.encode(serviceDate, forKey: .serviceDate)
        try c.encode(mileage, forKey: .mileage); try c.encode(cost, forKey: .cost)
        try c.encode(shop, forKey: .shop); try c.encode(notes, forKey: .notes)
        try c.encode(category, forKey: .category); try c.encode(deletedAt, forKey: .deletedAt)
    }

    var model: ServiceLog? {
        ServiceLog(
            id: id, vehicleId: vehicleId, name: name, date: serviceDate, mileage: mileage, cost: cost,
            shop: shop, notes: notes, category: ServiceCategory(rawValue: category) ?? .other
        )
    }
}

struct MaintenanceItemRow: Codable {
    let id: UUID
    let userId: UUID
    let vehicleId: UUID
    let name: String
    let status: String
    let dueDate: Date?
    let dueMileage: Int?
    let description: String
    let estimatedCostLow: Double
    let estimatedCostHigh: Double
    let category: String
    let diyDifficulty: Int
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
            description: description, estimatedCostLow: estimatedCostLow, estimatedCostHigh: estimatedCostHigh,
            category: category, diyDifficulty: diyDifficulty
        )
    }
}

struct DocumentRow: Codable {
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

struct OEMScheduleRow: Codable {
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
